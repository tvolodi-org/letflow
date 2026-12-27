# Stock: the first weeks with the stock module

This page is for the person who runs the company, not for a developer. It says what to have ready before the stock module is installed, what to do in the first week after it, and what you have to decide yourself. The general order of work is in the [administrator guide](en.md).

## 1. The order of the modules

The stock module stands on four other modules. Install them in this order; the Modules screen refuses a module whose needs are not installed yet.

1. Organisation
2. Locations
3. Catalogue items
4. Codes
5. Stock

HR is a separate module. Stock does not need it, so you do not install it for the stock module.

## 2. Before you install

* **A legal company.** **Work > Legal companies**: create the company with its name and its BIN (12 digits). Every site and every org unit belongs to one legal company, so this comes first.
* **Sites and org units.** **Work > Sites** and **Work > Departments**: the places the company works in and the units inside them. The legal company and the sites are typed in by hand — Letflow has no import for them. The org units can be imported (section 4); an imported org unit must name the legal company and the site it belongs to, so those two come first.
* **The places where the goods are kept.** **Work > Locations**: a warehouse, a zone, a shelf. The locations can be imported too (section 4).
* **Your storekeepers.** Write down who will work with the stock: the name, the e-mail and the sign-in each of them will use. You give them their role in section 4.

## 3. Installing it

1. Open **Company administration > Module lifecycle** (the Modules screen). The table lists the modules in the order they are to be installed.
2. Press **Install** on the row **Stock**. The dialog names the modules it needs and who may see its menu.
3. The screen asks for a reason, a short text. It offers a text you may keep; a reason in your own words is better.
4. Press **Install** in the dialog to confirm.

Afterwards the menu shows the stock screens: **Stock documents**, **Balances**, **Movements**, **Counts**, **Low stock**, **Quick count**. The documents you can make are: Receipt, Issue, Write off, Transfer, Hand over, Return, Opening balance. Their numbers are given out by the system, and each kind starts again at 1 every calendar year.

Counts are documents too, made on the **Counts** and **Quick count** screens, and their numbers also start again at 1 every year.

Installing a module gives nobody its menu. The menu items appear for the people who hold the role of the module (section 4).

## 4. What the administrator does after the install

One action on one screen each.

* **Give the storekeepers their role.** **Company administration > Groups**: a role is given to a group, and a person gets it by being a member of that group. Open the group that carries the role **STOREKEEPER** (the screen calls it *Storekeeper*) and add each storekeeper to it; the list of groups shows which roles each group gives. A person can be found there only after their first sign-in. If your sign-in service sends the role instead, that mapping must be ready before the first sign-in: the roles it sends are read once, at that sign-in.
* **Link each employee to his user.** **Work > Employees**: set the *User account* of every person who will work with the stock, so that a document carries the name of the person who made it.
* **Import the lists.** **Company administration > Import data**: if you have the lists as a file, import them (the list types *Departments*, *Locations* and *Items*). The screen reports every refused row with its reason; correct the file and upload it again.
* **Enter what is on the shelves today.** Make an **Opening balance** document (**Work > Stock documents > New document**) or import the list *Opening balance lines*, then have it approved.

## 5. What you have to decide

| Decision | What it changes | Safe default |
|---|---|---|
| Must a second person approve a count? (**Company administration > Approval rules**, the row *stock_quick_count*, step *Approval*) | On: the count waits until an administrator approves it. Off: the person who counted may approve their own count, and it is written into the audit log as a self-approval. | On, when the company has more than one person. A company created after 20 November 2026 starts with the switch off; an older company starts with it on. |
| The same for the opening balances (**Company administration > Approval rules**, *Stock opening balances*) | The same, for the document that carries the goods the company already had. | **(to be confirmed)** — nobody has settled it yet; decide it as you did the count. Until you do, it stands as the count does: off in a company created after 20 November 2026, on in an older one. |
| May a balance go below zero? (**Company administration > Negative balances**, register *Stock*) | Off: an issue larger than the balance is refused. On: it is posted and the balance is shown below zero. | Off. |
| Who may approve and reverse documents? | Approving a document needs the administrator role; the storekeeper makes the documents but cannot approve them. Reversing a document is allowed for the storekeeper too. | Name the people who hold the administrator role and write the names down. |

The first three are changed by an administrator who is signed in through the browser; a program with an access token is refused on these screens. Every change asks for a reason, and the reason is kept in the audit log with your name.

A stock row appears on the Approval rules screen only after the first document of that kind has been made: a process becomes active with its first document. So the count row shows up after the first quick count, and the opening-balances row after the first opening balance. You can leave the switch alone until then and come back to it.

## 6. What you do not need to do

* **No numbering to set up.** The system gives out the numbers of the documents.
* **No HR module.** The stock module does not need it.

## Where to ask

Your platform operator for anything marked *to be confirmed*.
