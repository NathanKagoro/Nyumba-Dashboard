# Nyumba Dashboard

A phone-first rental tracker for a small portfolio of apartments in Tanzania. All amounts are in TSh.

- **Properties and apartments:** each apartment shows whether it is paid up, owing, vacant or under maintenance.
- **Tenants:** contacts, ID, emergency contact, lease dates, rent and deposit, and how far they have paid.
- **Transaction log:** rent payments (M-Pesa, Tigo Pesa, Airtel Money, bank, cash) and costs in one list, grouped by month.
- **Reports:** income, costs and net by month, property and apartment.
- **Tour:** a guided walkthrough that loads sample data.

Rent paid in advance is spread across the months it covers.

- **Recurring costs:** a cost can repeat every month or every year and is added automatically when due.
- **Reminders:** Needs attention lists rent due soon, late rent, and property tax due within a month. With alerts turned on, the app also shows notifications: a month (or a week, for monthly payers) before rent is due, then on day 1, 3 and 7 after it is late, then weekly. Each tenant has a WhatsApp reminder button with a ready-made message in Kiswahili or English.
- **Works offline:** each device keeps a full copy of the data. Changes made offline sync when the connection is back.

## Pages

- `index.html` is the front page: what the app does, an install button (one tap on Android and computers, a short guide on iPhone, a QR code on computers) and the access request form.
- `app.html` is the app itself. Installed copies open it directly.

## Accounts

Accounts are by invitation, so nobody can create one without an admin's approval.

1. A landlord sends a request from the front page. No account is made.
2. An admin opens the **Admin** tab in the app, approves the request and picks what that account can use: reminders, WhatsApp button, property tax, repeating costs, split costs, reports, and the most apartments allowed. This creates a private invite link, valid for 30 days, that can be sent on WhatsApp or email.
3. The landlord opens the link and chooses a password. Before Neon Auth creates any account it asks the `authhook` Neon Function (`neon/authhook/index.mjs`), which only allows emails with an approved invite.
4. Admins can pause an account (the landlord can't open the app, the data is kept) and change its features at any time.

Landlords sign in with their email and password and can reset a forgotten password by email. The original dashboard signs in with `owner` as the email.

## Where the data is saved

The app is a single `index.html` file with no build step.

- **On GitHub Pages**, everything is saved to a Neon Postgres database (project `nyumba-dashboard`, Frankfurt), so the same properties appear on any phone or computer. Other devices pick up changes within a minute, or as soon as the app is opened.
- The app is set up for one owner and asks only for a password. The first visit asks you to choose it. Behind the scenes it signs in to one fixed account, and only that account can read or change the records.
- If it ever needs to serve more people, the database already keeps each account's records separate, so adding real sign-up is a change to the sign-in screen only.
- The table, access rules and helper functions are in `neon/schema.sql`, and the accounts, invites and admin functions in `neon/accounts.sql`. Sign-in uses Neon Auth and the app reads and writes through the Neon Data API, both reached from `NEON_URL` in `index.html`.
- Forgot the password: use "Forgot password?" on the sign-in screen to get a reset link by email. The original `owner` login has no real inbox, so its password is reset by an admin in the Neon console. Don't delete an account to reset it: its records stay tied to it.
- Anything saved on a phone before sign-in existed can be moved into the account with the "Move to my account" button.
- **As a Claude artifact on claude.ai**, the same file uses the artifact's own private database instead.
