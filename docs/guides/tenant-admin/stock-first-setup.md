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
* **Sites, units and places.** **Work > Sites** and **Work > Org units** for the structure of the company, **Work > Locations** for the places where the goods are kept (a warehouse, a zone, a shelf). All of them can be imported instead of typed (section 4).
* **Your storekeepers.** Write down who will work with the stock: the name, the e-mail and the sign-in each of them will use. You give them their role in section 4.

## 3. Installing it

1. Open **Admin > Module lifecycle** (the Modules screen). The table lists the modules in the order they are to be installed.
2. Press **Install** on the row **Stock**. The dialog names the modules it needs and who may see its menu.
3. The screen asks for a reason, a short text. It offers a text you may keep; a reason in your own words is better.
4. Press **Install** in the dialog to confirm.

Afterwards the menu shows the stock screens: **Stock documents**, **Balances**, **Movements**, **Counts**, **Low stock**, **Quick count**. The documents you can make are: Receipt, Issue, Write off, Transfer, Hand over, Return, Opening balance. Their numbers are given out by the system, and each kind starts again at 1 every calendar year.

Installing a module gives nobody its menu. The menu items appear for the people who hold the role of the module (section 4).

## 4. What the administrator does after the install

One action on one screen each.

* **Give the storekeepers their role.** **Admin > Users**: give the role **STOREKEEPER** (the screen calls it *Storekeeper*) to every person who will work with the stock. A role that comes from your sign-in service counts only from that person's first sign-in; a role given later is added here, on the person's own page (a person appears on this screen after their first sign-in).
* **Link each employee to his user.** **Work > Employees**: set the *User account* of every person who will work with the stock, so that a document carries the name of the person who made it.
* **Import the items and the places.** **Admin > Import data**: if you have the lists as a file, import them (the list types *Items* and *Locations*). The screen reports every refused row with its reason; correct the file and upload it again.
* **Enter what is on the shelves today.** Make an **Opening balance** document (**Work > Stock documents > New document**) or import the list *Opening balance lines*, then have it approved.

## 5. What you have to decide

| Decision | What it changes | Safe default |
|---|---|---|
| Must a second person approve a count? (**Admin > Approval rules**, the row *stock_quick_count*, step *Approval*) | On: the count waits until an administrator approves it. Off: the person who counted may approve their own count, and it is written into the audit log as a self-approval. | On, when the company has more than one person. A company created after 20 November 2026 starts with the switch off; an older company starts with it on. |
| The same for the opening balances (**Admin > Approval rules**, *Stock opening balances*) | The same, for the document that carries the goods the company already had. | Not decided yet: nobody has settled it. Decide it as you did the count. |
| May a balance go below zero? (**Admin > Negative balances**, register *Stock*) | Off: an issue larger than the balance is refused. On: it is posted and the balance is shown below zero. | Off. |
| Who may approve and reverse documents? | Approving a document needs the administrator role; the storekeeper makes the documents but cannot approve them. Reversing a document is allowed for the storekeeper too. | Name the people who hold the administrator role and write the names down. |

The first three are changed by an administrator who is signed in through the browser; a program with an access token is refused on these screens. Every change asks for a reason, and the reason is kept in the audit log with your name.

## 6. What you do not need to do

* **No numbering to set up.** The system gives out the numbers of the documents.
* **No HR module.** The stock module does not need it.

## Where to ask

Your platform operator for anything marked *to be confirmed*.
