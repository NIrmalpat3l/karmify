# karmify.

*Every rupee finds its way back.*

Karmify is an Android app for splitting shared expenses, built for hostel life.
You pay for the group from any UPI app, write who was there, and Karmify works
out who owes you what. Each payment is stored once: no more entering the same
expense twice, once as your spend and again as what friends owe you. It also
keeps track of your accounts (bank, cash, wallets, credit cards), so you
always know what's left in each.

## Download

**[⬇ Download Karmify for Android (APK, 45 MB)](https://github.com/NIrmalpat3l/karmify/raw/main/releases/karmify.apk)**

Works on almost every Android phone from the last several years (64-bit, Android 8.0+).
Older 32-bit phone? Use [karmify-armv7.apk](https://github.com/NIrmalpat3l/karmify/raw/main/releases/karmify-armv7.apk) instead.

To install: open the downloaded file on your phone and allow installing from
your browser or file manager when Android asks. If Google Play Protect shows a
warning, tap **Install anyway**. It warns because the app isn't from the Play
Store, not because anything was found. Karmify never asks for SMS, contacts or
access to other apps' notifications. It asks for the camera to scan QRs, and to
show its own reminder after you pay. Two more permissions are optional: **Usage
access** and **Appear on top** let Karmify come back by itself after you pay and
save the payment without a tap. They show it which app is open, never what's on
the screen.

> Version 0.9.0. It's signed with a development key: updates install over it,
> but a future Play Store version would need a fresh install. See
> [CHANGELOG.md](CHANGELOG.md) for what changed.

## How it works

**1. Scan and pay.** Tap the blue button and scan a shop's UPI QR. Karmify reads
the vendor's name and UPI ID (and the amount, if the QR has one).

**2. Say what it was for and who was in.** Type what it was for, then tap
your friends' avatars. Split equally or set custom amounts. Karmify picks a
category (food, groceries, transport, bills...) from your words and the shop's
QR, and you can change it with one tap.

Prefer typing? Write the names after `###` in the description:

| Note | Means |
|---|---|
| `dinner ### me rahul amit` | split equally three ways |
| `groceries ### rahul:400 amit:300` | exact amounts in ₹; the rest is yours |
| `chai ### me rahul:20 amit` | Rahul ₹20; the rest split between you and Amit |
| `movie ### rahul amit` | you paid for them; your share is zero |
| `shampoo` | no `###`: just yours |

**3. Pay.**
- **A shop QR:** pick any UPI app on your phone and it opens filled in. If a
  shop's sticker doesn't say it's a shop, tap **Is this a shop?** once. Some
  banks refuse this for small shops; Karmify then helps you pay inside the app.
- **A person:** Google Pay opens with the name and amount filled in. In other
  apps, or above ₹2,000, Karmify gives you the UPI ID and amount to copy.
- **Another app's checkout:** when a shopping or food app lets you pick a UPI
  app, choose **Karmify: split, then pay**, and then the app to pay with. The
  shop gets that app's own answer.

You don't have to mark payments as paid. Karmify saves them when the UPI app
reports success, or when your phone saw you enter your UPI PIN. It can't see the
bank's answer, so if the payment failed after the PIN, tap **It failed**.
Payments without a PIN, such as fingerprint or UPI Lite, are asked about.

**4. Paid somewhere else?** On the UPI app's receipt, tap **Share** and pick
**Karmify**: the amount, name, date and bank are filled in. For cash or anything
else, tap **Add payment** on Home. Pick a place you've paid before and Karmify
fills in how you usually split there.

**5. Or bring in the whole month.** Tap **Import** on Home and choose the
PDF statement from your bank, credit card, Google Pay, PhonePe or Paytm (or share
the PDF to Karmify). It reads every payment and works out who each one was for:
- Names you typed in the UPI note: "dinner rahul amit" is split three ways. Names
  it doesn't know yet, like in "pizza me priya", are offered with one tap.
- What you chose for the same shop before. After the same answer twice, it's
  filled in for you.
- On phones with Google's Gemini Nano, the phone's own AI model suggests the
  rest. AI guesses are always marked and never saved unless you accept them.

You tap who the others were for, once per shop, and save. Payments already in
Karmify are matched, not added twice, and the account ends on your bank's own
balance. You can undo the import right after saving.

**6. Settle up.** The People tab lists what everyone owes. Tap someone to
see every payment you shared, remind them on WhatsApp, pay what you owe, or
settle up (and pick the account the money went into).

**7. Know what's in each account.** On the Accounts tab, add your bank accounts,
cash, wallets and credit cards with their current balance. Each payment comes
out of one (Karmify picks the last one you used), so every balance stays up to
date. You can also:
- **Transfer** between your own accounts, like an ATM withdrawal (bank to cash)
  or paying a card bill.
- Record **money in**, like your allowance or a refund.
- Open an account to see its balance, this month's in and out, and every
  transaction in it.

Tap any payment to change its split, category or account, or delete it.

**8. See where it went.** Activity shows each month's transactions by date.
Switch to **Spending** to see the month's total next to last month's, and a
bar per category. Tap a category to see its payments.

## Privacy

Everything stays on your phone, in a local database. There is no server, no
account and no analytics. Karmify never reads your SMS. Shared receipts are read
on the phone by Google's ML Kit and the picture is deleted right after. Statement
PDFs are read on the phone too, and Karmify deletes its copy. Their passwords are
kept only if you say so, encrypted on the phone. AI suggestions come from a model
that runs on the phone; Google may collect usage and error data about it, but not
your payments. The camera is only
used while the scanner is open, and nothing it sees is saved.

## Good to know

- NPCI doesn't allow payment links from other apps to **personal** UPI IDs.
  Karmify gives Google Pay the QR instead, which is allowed up to ₹2,000. The
  other UPI apps we tested don't accept a QR this way.
- Payments made outside Karmify aren't picked up on their own; import your
  statement, share the receipt or tap **Add payment**.
- Statement layouts tested so far, with made-up statements: HDFC (NetBanking and
  email), SBI (YONO and email), Axis, HDFC and SBI credit cards, Google Pay,
  PhonePe and Paytm. Other banks often work too. If a statement doesn't say
  whether money went out or came in, Karmify asks. Scanned statements don't work.
- Android only. iOS doesn't let apps hand payments to other UPI apps this way.

## Build it yourself

Requires Flutter 3.35+ and the Android SDK.

```
cd app
flutter test                     # downloads a PDF library the first time
flutter run                      # on a connected phone with USB debugging
flutter build apk --release --split-per-abi
```

`flutter test test/screens_test.dart` opens every screen in light, dark, on a small
phone and with text at twice the size. Set `KARMIFY_SHOTS` to a folder to save a
picture of each.

The typeface is [Anek](https://github.com/EkType/Anek) by Ek Type, cut down to the
letters Karmify uses, under the [SIL Open Font License](app/fonts/OFL.txt).

```
app/        Flutter app
  lib/core/       note parser (### syntax), categories, account balances, money
  lib/data/       local SQLite database and app logic
  lib/platform/   UPI apps and QR scanner bridges
  lib/ui/         screens
  android/        includes MainActivity.kt with the native bridges
  test/           unit tests
prototype/  clickable HTML design prototype (open index.html)
releases/   prebuilt APKs
```

## Roadmap

- Monthly CSV export
- Budgets per category
- Back up to a file

## License

[MIT](LICENSE)
