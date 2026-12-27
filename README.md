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

## Where the data is saved

The app is a single `index.html` file with no build step.

- **On GitHub Pages**, everything is saved to a Neon Postgres database (project `nyumba-dashboard`, Frankfurt), so the same properties appear on any phone or computer. Other devices pick up changes within a minute, or as soon as the app is opened.
- The app is set up for one owner and asks only for a password. The first visit asks you to choose it. Behind the scenes it signs in to one fixed account, and only that account can read or change the records.
- If it ever needs to serve more people, the database already keeps each account's records separate, so adding real sign-up is a change to the sign-in screen only.
- The table, access rules and helper functions are in `neon/schema.sql`. Sign-in uses Neon Auth and the app reads and writes through the Neon Data API, both reached from `NEON_URL` in `index.html`.
- Forgot the password: delete the owner account under Auth > Users in the Neon console, open the app and choose a new one. The records are kept and attach to the new account on first sign-in.
- Anything saved on a phone before sign-in existed can be moved into the account with the "Move to my account" button.
- **As a Claude artifact on claude.ai**, the same file uses the artifact's own private database instead.
