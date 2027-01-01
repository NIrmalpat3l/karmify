# Changelog

## 0.9.0: A new look

- **Every screen is redesigned.** What friends owe you is a yellow coupon with a
  stub for each person. The stubs tear off once a payment is saved, and settling
  up tears off the last one. What you owe is pink. Your payments are lines in a
  notebook.
- **Light and dark.** Karmify follows your phone, or choose one in
  **Accounts > Settings**.
- **Home says more at a glance:** who owes you how much, what you owe, and what's
  in your accounts. Your last five payments are right below.
- **Tabs keep their place** when you switch between them, and Back leads to Home.
- **Easier to use with large text, a screen reader, or less motion.** Every screen
  is tested with text at twice the size.
- New app icon. Its shape follows your wallpaper's colours if you use themed icons.
- The letters come with the app, so nothing is downloaded to show text.

## 0.8.1: Money out is money out

- **Fixed: some statements had money out counted as money in.** It happened when a
  bank lines up its titles and amounts differently, or prints no running balance.
  Karmify now weighs everything the page says: the balance, the columns, plus and
  minus signs, Dr/Cr, and words like "Paid to".
- **Already imported one of those?** Import the same PDF again. Karmify finds the
  payments saved the wrong way round and puts them right, without adding any twice.
- **Google Pay, PhonePe and Paytm statements** can be imported too. Each payment
  goes to the account it was made from, and Paytm's include the note you typed.
- **When a statement doesn't say which way the money went, Karmify tells you.** Turn
  one line around, or swap them all.
- The same payment in your bank's statement and in the app's is saved once.

## 0.8.0: Import your bank statement

- **Import a statement PDF** from your bank or credit card: from Home, from
  Accounts, or by sharing the PDF to Karmify. Locked PDFs work; Karmify can
  remember the password, encrypted on the phone.
- **It says whether it read everything.** The payments are checked against the
  bank's running balance, line by line.
- **It fills in who each payment was for**, from the names in your UPI note and
  from how you sorted the same shop before. One tap answers every payment to a
  shop, and your answers count for the next statement.
- **New friends come from your notes.** For "pizza me priya karan" it offers to
  add Priya and Karan with one tap. If a name isn't clear, it asks instead of
  splitting without them.
- **AI suggestions** on phones that have Gemini Nano. The model runs on the
  phone, its guesses are marked, and it can only name people you know.
- **Add a payment by hand** from Home, for cash or anything paid elsewhere. Pick a
  place you've paid before and Karmify fills in how you usually split there. An
  earlier day works too.
- **Nothing twice.** Payments you already have are matched and confirmed instead
  of added again, and so are statements you import a second time.
- **Money in** from a friend can come off what they owe you. Cash withdrawals,
  card bills and moves between your own accounts become transfers.
- **Your balance matches the bank's** after an import, and an import can be undone.
- The payment screen now offers the people you usually split with at that shop.
- Needs Android 8.0 or later (was 7.0).

## 0.7.0: Karmify at checkout, and payments that save themselves

- **Karmify in other apps' UPI list.** When another app asks for a UPI payment
  and lets you pick any app, choose **Karmify: split, then pay**. Say what it's
  for and who's in, then pick the UPI app to pay with. The other app gets that
  UPI app's own answer, exactly as if you had picked it directly. Some
  checkouts only list a fixed set of apps; look under "Other UPI apps" there.
- **Payments save themselves.** If the UPI app reports how it went, that
  decides. If it says nothing, as most do, Karmify saves the payment when the
  phone saw you enter your UPI PIN, and marks it **Not confirmed** until you've
  looked at it. Tap **It failed** if the bank said no. This needs Usage access,
  the same permission that lets Karmify come back by itself.
- **It still asks when it can't know:** payments approved with a fingerprint or
  from UPI Lite show no PIN screen, and some apps answer "submitted".
- **More shop QRs open filled in in every UPI app.** Many shops' stickers don't
  say they belong to a shop, so Karmify treated them as people. It now knows
  more of them, and for the rest you can tap **Is this a shop?** once. If the
  bank declines it, Karmify offers to pay inside the app instead.
- A receipt you share now completes a payment that was already saved, or offers
  to remove it if the receipt says it failed.
- Fixed: typing `###` in the description made it disappear at once.
- Karmify now opens on a dark screen instead of a white flash.

## 0.6.0: Comes back by itself

- **Karmify waits behind the UPI app** and asks "Did it go through?" when
  you're back. One tap saves the split, and if it failed you can try again.
- **Comes back on its own** a few seconds after you enter your PIN, in every
  UPI app. Turn on two permissions once: Usage access (which app is open, never
  what's on the screen) and Appear on top. Both are optional.
- **Pay people with any app.** GPay is still the one that opens filled in. For
  the others, a small window lets you copy the UPI ID and the amount.
- Softer transitions when leaving and coming back.

## 0.5.0: Karmify's own scanner

- **A new scanner screen** in Karmify's look, with a light for dark places and
  a shortcut to type the UPI ID instead. A QR that isn't for UPI is pointed
  out, and scanning continues.
- **Camera permission.** Android asks for it the first time you scan. If you
  say no, you can still scan with Google's scanner, which doesn't need it.
- The download is 6 MB bigger because QR reading works offline from the first
  scan.

## 0.4.0: Pay people from Karmify, and share receipts

- **Paying a person opens filled in.** Scan their QR, enter the amount and tap
  **Pay with GPay**: Google Pay opens with the name and amount ready, and you
  only confirm with your PIN. GPay is the only app that supports this, up to
  ₹2,000 per payment (NPCI's limit). Above that, the UPI ID is copied for you.
- **Share a receipt to Karmify.** Paid in another app? Tap Share on its
  receipt and pick Karmify. The amount, name, date, reference and bank are read
  on your phone; you just pick the people. Failed payments and ones you already
  saved are not added.
- **Payments no longer go missing.** Karmify asks "Did this payment go
  through?" as soon as you're back, and keeps every unanswered payment
  instead of only the last one. A notification brings you back from the UPI app.
- **Clearer cards.** The name from the QR is on top, with your description in
  smaller text below.
- Paying a person hides credit cards and cash, which UPI can't use for that.
- The download is bigger because the receipt reader works offline.

## 0.3.2: Paying people inside the UPI app

- **Payments to people now happen inside the UPI app.** Banks decline a
  payment to a personal UPI ID when another app starts it, even after you
  enter your PIN (0.3.1 still hit this). For a typed or personal UPI ID,
  Karmify now saves your split, copies the UPI ID and opens the app you pick.
  Paste the ID there and pay; when you come back, Home asks whether it went
  through.
- **Shop QRs are unchanged.** A scanned merchant QR is still paid straight
  from Karmify.

## 0.3.1: Payments that banks were declining

- **Fixed "UPI system is facing some technical issue".** Karmify added its own
  transaction reference to every payment link. On a personal UPI ID that makes
  banks treat the payment as a merchant request, and they fail it. Payments to
  a typed UPI ID now use the plain person-to-person form.
- **Scanned QRs are passed on exactly as printed.** Karmify used to rebuild
  the link and drop the shop's merchant code, reference and signature. Now only
  a missing amount or note is added, and signed QRs are never changed.
- **If an app still declines,** Karmify offers to open that app so you pay
  inside it. The UPI ID is copied for you, and Home asks afterwards whether the
  payment went through.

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
