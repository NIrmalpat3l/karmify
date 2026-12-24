# Changelog

## 0.3.0: Categories and spending

- **Categories.** Every payment gets one: food, groceries, transport,
  travel, shopping, entertainment, bills, health, education, personal care,
  rent or other. Karmify guesses it from what you wrote, then from the
  merchant code in a shop's UPI QR, then from the shop's name. Change it with
  one tap on the payment screen.
- **Spending analysis.** Activity → Spending shows the month's total, how it
  compares with last month, and a bar per category. Switch between your share
  and everything you paid. Tap a category to see its payments.
- **Easier splitting.** Write what it was for, then tap people's avatars to
  add them. Choose Equally or Custom amounts per person. Typing
  `### me rahul` still works.
- **Account cards.** Choosing an account is now a row of mini cards you can
  swipe.
- **People.** The list is compact. Tap someone to see what they owe, settle
  up, remind or pay them, and every payment you shared.
- **Activity.** Switch between months, and see transactions grouped by date
  with each day's spend.
- Amounts accept up to two decimals (₹45.50) everywhere.

Your existing payments get a category when you update.

## 0.2.0: Accounts

- **Accounts tab.** Add bank accounts, cash, wallets and credit cards with
  their current balance. Karmify keeps each balance up to date.
- Every payment comes out of an account. The last one you used is picked for
  you; change it on the payment screen.
- **Transfer** between your accounts (ATM withdrawal, card bill) and record
  **money in** (allowance, refunds).
- Each account has its own screen: balance, this month's in and out, and its
  transactions.
- Settling up with someone can record the money in an account.
- Payments, transfers and money in can be deleted. Tap a payment to change its
  account.
- Home shows the total in your accounts under the "Hostel owes you" card.
- Settings moved to the gear button on the Accounts tab.
- Fix: backing out of the QR scanner while it was opening showed "Scanner
  unavailable".

Your existing payments and balances are kept when you update.

## 0.1.0: First release

- Scan a UPI QR, write who it was for (`dinner ### me rahul amit`) and pay
  through any UPI app on your phone.
- Per-person balances with remind, pay and settle.
- Karmify never reads SMS.
