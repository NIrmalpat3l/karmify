# karmify.

*Every rupee finds its way back.*

Karmify is an Android app for splitting shared expenses, built for hostel life.
You pay for the group from any UPI app, write who was there, and Karmify works
out who owes you what. Each payment is stored once: no more entering the same
expense twice, once as your spend and again as what friends owe you.

## Download

**[⬇ Download Karmify for Android (APK, 26 MB)](https://github.com/NIrmalpat3l/karmify/raw/main/releases/karmify.apk)**

Works on almost every Android phone from the last several years (64-bit, Android 7.0+).
Older 32-bit phone? Use [karmify-armv7.apk](https://github.com/NIrmalpat3l/karmify/raw/main/releases/karmify-armv7.apk) instead.

To install: open the downloaded file on your phone and allow installing from
your browser or file manager when Android asks. If Google Play Protect shows a
warning, tap **Install anyway**. It warns because the app isn't from the Play
Store, not because anything was found.

> This is an early version (0.1.0), signed with a development key. Updates
> install over it, but a future Play Store version would need a fresh install.

## How it works

**1. Scan and pay.** Tap the lime button and scan a shop's UPI QR. Karmify reads
the vendor's name and UPI ID (and the amount, if the QR has one).

**2. Say who it was for.** Add a note after `###`:

| Note | Means |
|---|---|
| `dinner ### me rahul amit` | split equally three ways |
| `groceries ### rahul:400 amit:300` | exact amounts in ₹; the rest is yours |
| `chai ### me rahul:20 amit` | Rahul ₹20; the rest split between you and Amit |
| `movie ### rahul amit` | you paid for them; your share is zero |
| `shampoo` | no `###`: just yours |

**3. Pick any UPI app.** A "Pay with" sheet lists every UPI app on your phone
(GPay, PhonePe, Paytm, super.money, PayZapp, your bank's app...). You confirm
with your PIN there. When it reports success, the split is saved straight away.

**4. Bank SMS fill the gaps.** Paid outside Karmify? It reads your bank SMS
(with your permission) and shows untagged payments on Home so you can add a note.
Money a friend sends you back is matched to them by their UPI ID.

**5. Settle up.** The People tab shows each balance, with buttons to remind
someone on WhatsApp, pay what you owe, or mark it settled.

## Privacy

Everything stays on your phone, in a local database. There is no server, no
account and no analytics. SMS access is read-only and used only to find bank
transactions.

## Good to know

- UPI apps sometimes limit payments to **personal** UPI IDs when another app
  starts them. Shop QRs usually go through fine. If an app declines, try
  another, or use **Already paid** to record it.
- SMS formats differ by bank. HDFC, SBI, ICICI and Axis formats are covered so
  far. If your bank's payments don't show up, open an issue with a sample
  message, with the account number and names replaced by X.
- Android only. iOS doesn't allow apps to read SMS or hand payments to other
  UPI apps this way.

## Build it yourself

Requires Flutter 3.35+ and the Android SDK.

```
cd app
flutter test                     # note, SMS and UPI parsing tests
flutter run                      # on a connected phone with USB debugging
flutter build apk --release --split-per-abi
```

```
app/        Flutter app
  lib/core/       note parser (### syntax), bank SMS parser, money helpers
  lib/data/       local SQLite database and app logic
  lib/platform/   SMS inbox, UPI apps and QR scanner bridges
  lib/ui/         screens
  android/        includes MainActivity.kt with the native bridges
  test/           unit tests
prototype/  clickable HTML design prototype (open index.html)
releases/   prebuilt APKs
```

## Roadmap

- Read payee names from GPay/PhonePe notifications
- Monthly CSV export
- More bank SMS formats

## License

[MIT](LICENSE)
