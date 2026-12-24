import React from 'react'
import { Link } from 'react-router-dom'
import { Lock } from 'lucide-react'
import { useAccess } from '@/auth/access/useAccess'
import { EmptyState } from './EmptyState'
import { useFeedbackMessages } from './feedbackMessages'

/** The one no-access surface of the web (the platform NOTES rule 22(g)): the shared EmptyState, with the
 *  recovery link as its action. The page name is not in the title: the same surface answers every area. */
export function PermissionDenied(): React.ReactElement {
  const { isCandidate } = useAccess()
  const m = useFeedbackMessages()

  return (
    <EmptyState
      data-testid="permission-denied"
      icon={<Lock className="lf-icon lf-empty__icon" aria-hidden="true" />}
      title={m.permissionDeniedTitle}
      text={m.permissionDenied}
      action={isCandidate ? <Link to="/exam">{m.goToExams}</Link> : <Link to="/tasks">{m.myTasks}</Link>}
    />
  )
}
