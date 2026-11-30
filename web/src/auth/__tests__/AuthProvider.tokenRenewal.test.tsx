// @vitest-environment jsdom
/**
 * T-0747: the access token (300 s) is renewed before it expires, with no page
 * navigation. Uses a REAL oidc-client-ts UserManager (the one the callback
 * stores the user in) and a fake clock; only the token endpoint (fetch) is faked.
 *
 * TR-01: with a 300 s token a refresh_token request is made before 300 s.
 * TR-02: a refused renewal raises 'auth:session-expired' (the redirect to the login).
 */

import * as jestDomMatchers from "@testing-library/jest-dom/matchers";
import { render, cleanup, act } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { User, UserManager } from "oidc-client-ts";
expect.extend(jestDomMatchers);

const { mockSetToken, holder } = vi.hoisted(() => ({
  mockSetToken: vi.fn(),
  holder: { manager: null as unknown },
}));

vi.mock("@/api/client", () => ({
  clearToken: vi.fn(),
  setToken: mockSetToken,
  tryRestoreE2eSession: vi.fn(() => null),
}));

vi.mock("../OidcManager", async (importOriginal) => {
  const actual = await importOriginal<typeof import("../OidcManager")>();
  return { ...actual, getOidcManager: vi.fn(async () => holder.manager) };
});

vi.mock("@/api/me", () => ({
  meApi: {
    getAccessWithToken: vi.fn(async () => ({
      roles: [],
      permissions: [],
      platform_tenant: false,
    })),
  },
}));
vi.mock("../tenantType", () => ({
  fetchTenantTypeForSlug: vi.fn(async () => "production"),
}));

import { AuthProvider } from "../AuthProvider";
import { AuthContext } from "../AuthContext";
import { buildOidcSettings } from "../OidcManager";

const AUTHORITY = "http://idp.test/realms/r";
const NOW_S = 1_800_000_000;

function tokenResponse(access: string) {
  return new Response(
    JSON.stringify({
      access_token: access,
      token_type: "Bearer",
      expires_in: 300,
      refresh_token: "r2",
    }),
    { status: 200, headers: { "Content-Type": "application/json" } },
  );
}

async function setup(
  fetchImpl: (url: string, init?: RequestInit) => Promise<Response>,
) {
  vi.useFakeTimers({
    toFake: [
      "setTimeout",
      "clearTimeout",
      "setInterval",
      "clearInterval",
      "Date",
    ],
  });
  vi.setSystemTime(NOW_S * 1000);
  const fetchMock = vi.fn(fetchImpl);
  vi.stubGlobal("fetch", fetchMock);
  const manager = new UserManager(buildOidcSettings(AUTHORITY, "letflow-web"));
  // The redirect itself is a browser navigation, which jsdom does not implement.
  vi.spyOn(manager, "signinRedirect").mockResolvedValue(undefined);
  holder.manager = manager;
  // what signinRedirectCallback leaves behind: user in the store, timers loaded
  const user = new User({
    access_token: "a1",
    token_type: "Bearer",
    refresh_token: "r1",
    expires_at: NOW_S + 300,
    profile: {} as never,
  });
  await manager.storeUser(user);
  manager.events.load(user); // signinRedirectCallback does both
  let ctx: import("../AuthContext").AuthContextValue | null = null;
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={qc}>
      <AuthProvider>
        <AuthContext.Consumer>
          {(v) => {
            ctx = v ?? null;
            return null;
          }}
        </AuthContext.Consumer>
      </AuthProvider>
    </QueryClientProvider>,
  );
  await act(async () => {
    await vi.advanceTimersByTimeAsync(0);
  });
  return { fetchMock, getCtx: () => ctx };
}

beforeEach(() => {
  mockSetToken.mockClear();
});

afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe("AuthProvider token renewal", () => {
  it("TR-01: renews with the refresh token before a 300 s token expires", async () => {
    const { fetchMock } = await setup(async () => tokenResponse("a2"));
    const onExpired = vi.fn();
    window.addEventListener("auth:session-expired", onExpired);

    await act(async () => {
      await vi.advanceTimersByTimeAsync(299_000);
    });

    const tokenCalls = fetchMock.mock.calls.filter(([u]) =>
      String(u).endsWith("/token"),
    );
    expect(tokenCalls).toHaveLength(1);
    expect(String(tokenCalls[0][1]?.body)).toContain(
      "grant_type=refresh_token",
    );
    expect(mockSetToken).toHaveBeenCalledWith("a2");
    expect(onExpired).not.toHaveBeenCalled();
    window.removeEventListener("auth:session-expired", onExpired);
  });

  it("TR-02: a refused refresh sends the user to the login (session-expired), once", async () => {
    const { fetchMock } = await setup(
      async () =>
        new Response('{"error":"invalid_grant"}', {
          status: 400,
          headers: { "Content-Type": "application/json" },
        }),
    );
    const onExpired = vi.fn();
    window.addEventListener("auth:session-expired", onExpired);

    await act(async () => {
      await vi.advanceTimersByTimeAsync(299_000);
    });

    expect(
      fetchMock.mock.calls.some(([u]) => String(u).endsWith("/token")),
    ).toBe(true);
    expect(onExpired).toHaveBeenCalledTimes(1);
    window.removeEventListener("auth:session-expired", onExpired);
  });
});

describe("AuthProvider token renewal: failures and long sessions (T-1400)", () => {
  const tokenCallsOf = (fetchMock: ReturnType<typeof vi.fn>) =>
    fetchMock.mock.calls.filter(([u]) => String(u).endsWith("/token"));

  it("TR-04: a transient failure is retried with backoff and keeps the refresh token", async () => {
    let n = 0;
    const { fetchMock } = await setup(async () =>
      ++n === 1 ? new Response("oops", { status: 500 }) : tokenResponse("a2"),
    );
    const onExpired = vi.fn();
    window.addEventListener("auth:session-expired", onExpired);

    await act(async () => {
      await vi.advanceTimersByTimeAsync(299_000);
    });

    const calls = tokenCallsOf(fetchMock);
    // oidc-client-ts re-arms its expiring timer on every getUser() (1 s once inside
    // the 60 s window); the retry cycle must ignore that and keep its own backoff.
    expect(calls.length).toBe(2);
    expect(String(calls[1][1]?.body)).toContain("refresh_token=r1");
    expect(mockSetToken).toHaveBeenCalledWith("a2");
    expect(onExpired).not.toHaveBeenCalled();
    window.removeEventListener("auth:session-expired", onExpired);
  });

  it("TR-05: a terminal error (invalid_grant) is not retried in a loop", async () => {
    const { fetchMock } = await setup(
      async () =>
        new Response('{"error":"invalid_grant"}', {
          status: 400,
          headers: { "Content-Type": "application/json" },
        }),
    );
    await act(async () => {
      await vi.advanceTimersByTimeAsync(299_000);
    });
    // the one refresh grant, then nothing more
    const before = tokenCallsOf(fetchMock).length;
    expect(before).toBe(1);
    await act(async () => {
      await vi.advanceTimersByTimeAsync(120_000);
    });
    expect(tokenCallsOf(fetchMock).length).toBe(before);
    expect(mockSetToken).not.toHaveBeenCalled();
  });

  it("TR-06: 60 minutes of 300 s tokens: renewed every cycle, never signed out", async () => {
    let n = 0;
    const { fetchMock } = await setup(async () => tokenResponse(`a${++n + 1}`));
    const onExpired = vi.fn();
    window.addEventListener("auth:session-expired", onExpired);

    await act(async () => {
      await vi.advanceTimersByTimeAsync(3_600_000);
    });

    expect(tokenCallsOf(fetchMock).length).toBeGreaterThanOrEqual(11);
    expect(mockSetToken).toHaveBeenLastCalledWith(`a${n + 1}`);
    expect(onExpired).not.toHaveBeenCalled();
    window.removeEventListener("auth:session-expired", onExpired);
  });

  it("TR-07: after sleep (clock jumped past expiry) a visibilitychange renews at once", async () => {
    const { fetchMock } = await setup(async () => tokenResponse("a2"));
    vi.setSystemTime((NOW_S + 400) * 1000); // timers did not fire while asleep
    expect(tokenCallsOf(fetchMock)).toHaveLength(0);

    await act(async () => {
      document.dispatchEvent(new Event("visibilitychange"));
      await vi.advanceTimersByTimeAsync(0);
    });

    expect(tokenCallsOf(fetchMock)).toHaveLength(1);
    expect(mockSetToken).toHaveBeenCalledWith("a2");
  });
});
