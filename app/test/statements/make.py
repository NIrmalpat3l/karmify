"""Makes the PDFs used by statement_test.dart. All names, numbers and payments
are made up. The layouts copy how the banks place their columns.

    pip install pymupdf && python make.py [the ones to make, or all]
"""
import fitz, os, random, sys
HERE = os.path.dirname(os.path.abspath(__file__))
FONT = 'helv'

def width(t, s): return fitz.get_text_length(t, fontname=FONT, fontsize=s)

class Doc:
    def __init__(self, w=595, h=842, size=8):
        self.d = fitz.open(); self.w, self.h, self.size = w, h, size; self.new()
    def new(self): self.p = self.d.new_page(width=self.w, height=self.h); self.y = 40
    def at(self, x, t, right=False, y=None, size=None):
        s = size or self.size
        if right: x -= width(t, s)
        self.p.insert_text((x, y or self.y), t, fontsize=s, fontname=FONT)
    def save(self, name, pw=None):
        kw = dict(encryption=fitz.PDF_ENCRYPT_AES_256, user_pw=pw, owner_pw=pw + 'o') if pw else {}
        self.d.set_metadata({}); self.d.save(os.path.join(HERE, name), garbage=4, deflate=True, no_new_id=True, **kw)

def wrap(t, w, size, words=False):
    """Banks cut the text at the column's edge, some between words."""
    out = []
    while t:
        n = len(t)
        while width(t[:n], size) > w: n -= 1
        if words and n < len(t) and ' ' in t[:n]: n = t[:n].rindex(' ') + 1
        out.append(t[:n].rstrip() if words else t[:n]); t = t[n:]
    return out

def money(p):
    r, d = divmod(abs(p), 100); s = str(r)
    if len(s) > 3:
        head, tail = s[:-3], s[-3:]; parts = []
        while head: parts.insert(0, head[-2:]); head = head[:-2]
        s = ','.join(parts + [tail])
    return f'{s}.{d:02d}'

# date, text, reference, paise (minus = out)
HDFC = [
 ('01/12/2026', 'UPI-SHARMA DHABA-SHARMADHABA22@OKAXIS-UTIB0000553-633512340001-DINNER RAHUL AMIT', '0000633512340001', -45000),
 ('01/12/2026', 'UPI-HOSTEL CANTEEN-PAYTMQR281005050101@PAYTM-YESB0PTMUPI-633512340002-UPI', '0000633512340002', -6000),
 ('02/12/2026', 'UPI-RAHUL KUMAR-RAHUL.K@OKICICI-ICIC0000001-633612340003-DINNER SHARE', '0000633612340003', 15000),
 ('03/12/2026', 'ATW-416021XXXXXX4321-S1ANMU12-MUMBAI', '0000000000004412', -200000),
 ('04/12/2026', 'UPI-DMART READY-DMART-22@HDFCBANK-HDFC0000001-633812340004-GROCERIES HOSTEL', '0000633812340004', -124050),
 ('05/12/2026', 'NEFT CR-SBIN0004343-SURESH PATEL-NIRMAL-SBIN326339123456', 'SBIN326339123456', 800000),
 ('06/12/2026', 'UPI-PIZZA POINT-PIZZAPOINT@YBL-YESB0YBLUPI-634012340005-PIZZA ME PRIYA KARAN', '0000634012340005', -96000),
 ('08/12/2026', 'POS 416021XXXXXX4321 DECATHLON SPORTS IN', '0000634212340006', -149900),
 ('09/12/2026', 'UPI-CRED CLUB-CRED.CLUB@AXISB-UTIB0000114-634312340007-PAYMENT ON CRED', '0000634312340007', -350000),
 ('10/12/2026', 'UPI-HOSTEL CANTEEN-PAYTMQR281005050101@PAYTM-YESB0PTMUPI-634412340008-UPI', '0000634412340008', -6000),
 ('12/12/2026', 'IMPS-634612340009-AMIT SINGH-KKBK-XXXXXXXX8812-RENT', '0000634612340009', -250000),
 ('15/12/2026', 'UPI-AMIT SINGH-AMIT99@YBL-YESB0YBLUPI-634912340010-SENT USING PAYTM U', '0000634912340010', -20000),
 ('18/12/2026', 'DEBIT CARD ANNUAL FEE-DEC26 181226-MIR2635012345', 'MIR2635012345', -23600),
 ('22/12/2026', 'UPI-SHARMA DHABA-SHARMADHABA22@OKAXIS-UTIB0000553-635612340011-LUNCH ME RAHUL', '0000635612340011', -32000),
 ('31/12/2026', 'INTEREST PAID TILL 31-DEC-2026', '000000000000000', 4200),
]

def hdfc_b():
    """The one from NetBanking: DD/MM/YY, text cut anywhere, seven columns."""
    d = Doc(612, 792, 7); xs = dict(date=30, text=68, ref=282, val=370, wd=470, dep=530, bal=596)
    def head(first):
        d.at(440, 'Page No .: ' + str(len(d.d)), y=30)
        if first:
            for i, t in enumerate(['HDFC BANK LIMITED', 'MR NIRMAL TEST', 'ROOM 12 BOYS HOSTEL', 'Account No : 50100123454321 OTHER', 'Statement of account', 'From : 01/12/2026  To : 31/12/2026']): d.at(30, t, y=50 + i * 12)
        d.y = 140
        for k, t in [('date', 'Date'), ('text', 'Narration'), ('ref', 'Chq./Ref.No.'), ('val', 'Value Dt')]: d.at(xs[k], t)
        for k, t in [('wd', 'Withdrawal Amt.'), ('dep', 'Deposit Amt.'), ('bal', 'Closing Balance')]: d.at(xs[k], t, True)
        d.y += 16
    def foot():
        d.at(30, 'HDFC BANK LIMITED', y=740); d.at(30, '*Closing balance includes funds earmarked for hold and uncleared funds', y=750)
        d.at(30, 'Contents of this statement will be considered correct if no error is reported within 30 days of receipt of statement.', y=760)
    head(True); bal = opening = 1850000; dr = cr = 0; n = [0, 0]
    rows = HDFC * 2  # enough for a second page
    for i, (day, t, ref, amt) in enumerate(rows):
        day = day if i < len(HDFC) else day  # the second half repeats with other numbers
        if i >= len(HDFC): t = t.replace('6335', '7335').replace('634', '734'); ref = ref.replace('6335', '7335').replace('634', '734')
        lines = wrap(t, xs['ref'] - xs['text'] - 6, 7)
        if d.y + 9 * len(lines) > 720: foot(); d.new(); head(False)
        s = day[:6] + day[8:]; bal += amt
        d.at(xs['date'], s); d.at(xs['ref'], ref); d.at(xs['val'], s)
        d.at(xs['wd'] if amt < 0 else xs['dep'], money(amt), True); d.at(xs['bal'], money(bal), True)
        for l in lines: d.at(xs['text'], l); d.y += 9
        d.y += 3; dr += -min(amt, 0); cr += max(amt, 0); n[amt > 0] += 1
    d.y += 14
    d.at(30, 'STATEMENT SUMMARY :-'); d.y += 12
    for x, t in [(30, 'Opening Balance'), (130, 'Dr Count'), (200, 'Cr Count'), (280, 'Debits'), (380, 'Credits'), (480, 'Closing Bal')]: d.at(x, t)
    d.y += 11
    for x, t in [(30, money(opening)), (130, str(n[0])), (200, str(n[1])), (280, money(dr)), (380, money(cr)), (480, money(bal))]: d.at(x, t)
    foot(); d.save('hdfc_netbanking.pdf', '98765432')

def hdfc_a():
    """The one HDFC emails: DD/MM/YYYY, zeros in the empty column."""
    d = Doc(size=7.5); xs = dict(date=36, text=95, wd=400, dep=475, bal=560)
    for t in ['HDFC BANK', 'Smart Account Statement', 'Account Number : 50100123454321', 'Statement From : 01/12/2026 To 31/12/2026']: d.at(36, t); d.y += 12
    for x, t in [(36, 'Opening Balance'), (180, 'Debit Amount'), (300, 'Credit Amount'), (430, 'Closing Balance')]: d.at(x, t)
    d.y += 11; bal = 1850000; tot = bal + sum(r[3] for r in HDFC)
    for x, t in [(36, money(bal)), (180, money(sum(-r[3] for r in HDFC if r[3] < 0))), (300, money(sum(r[3] for r in HDFC if r[3] > 0))), (430, money(tot))]: d.at(x, t)
    d.y += 24
    d.at(36, 'Txn Date'); d.at(95, 'Narration')
    for k, t in [('wd', 'Withdrawals'), ('dep', 'Deposits'), ('bal', 'Closing Balance')]: d.at(xs[k], t, True)
    d.y += 14
    for day, t, ref, amt in HDFC:
        bal += amt; lines = wrap(f'{t} Value Dt {day} Ref {ref[-12:]}', 215, 7.5, True)
        if d.y + 10 * len(lines) > 780: d.new()
        d.at(36, day); d.at(xs['wd'], money(max(-amt, 0)), True); d.at(xs['dep'], money(max(amt, 0)), True); d.at(xs['bal'], money(bal), True)
        for l in lines: d.at(95, l); d.y += 10
        d.y += 5
    d.y += 10; d.at(36, 'This is a computer generated statement and does not require signature.')
    d.save('hdfc_email.pdf')

SBI = [
 ('01', 'UPI/DR/633512350001/SHARMA D/UTIB/sharmadhab/DINN', '-', -27000),
 ('02', 'UPI/CR/633612350002/AMIT SIN/YESB/amit99@ybl/share', '-', 9000),
 ('05', 'UPI/DR/633912350003/HOSTEL C/YESB/paytmqr281/UPI', '-', -4000),
 ('07', 'ATM WDL ATM CASH 1234 SBI HOSTEL ROAD', '-', -100000),
 ('10', 'UPI/DR/634412350004/ZEPTO MA/HDFC/zepto.payu/Paym', '-', -31400),
 ('15', 'UPI/DR/634912350005/RAHUL KU/ICIC/rahul.k@ok/auto', '-', -12000),
 ('25', 'INTEREST CREDIT', '-', 3100),
]

def sbi_email():
    d = Doc(size=7.5); xs = dict(date=36, text=90, ref=330, cr=420, dr=490, bal=560)
    for t in ['State Bank of India', 'Account Number Status', 'XXXXXXX0917 OPEN', 'Statement Period: 01-12-26 to 31-12-26']: d.at(36, t); d.y += 12
    d.y += 8
    d.at(36, 'Date'); d.at(90, 'Transaction Reference'); d.at(330, 'Ref.No./Chq.No.')
    for k, t in [('cr', 'Credit'), ('dr', 'Debit'), ('bal', 'Balance')]: d.at(xs[k], t, True)
    d.y += 14; bal = 420000
    d.at(90, 'Your Opening Balance on 01-12-26:'); d.at(xs['bal'], money(bal), True); d.y += 14
    for day, t, ref, amt in SBI:
        bal += amt; d.at(36, f'{day}-12-26'); d.at(330, ref)
        d.at(xs['cr'], money(amt) if amt > 0 else '0', True); d.at(xs['dr'], money(amt) if amt < 0 else '0', True); d.at(xs['bal'], money(bal), True)
        for l in wrap(t, 200, 7.5): d.at(90, l); d.y += 10
        d.y += 5
    d.at(90, 'Your Closing Balance on 31-12-26:'); d.at(xs['bal'], money(bal), True); d.y += 20
    d.at(36, 'Please do not share your ATM, Debit/Credit card number, PIN and OTP with anyone.')
    d.save('sbi_email.pdf')

def sbi_yono():
    """Dates split over two lines, long texts, a branch after each."""
    d = Doc(size=7.5); xs = dict(date=30, val=75, text=125, ref=300, dr=410, cr=480, bal=565)
    for t in ['STATE BANK OF INDIA', 'Account Number : 00000020123450917', 'Statement From : 01-12-2026 to 31-12-2026']: d.at(30, t); d.y += 12
    d.y += 8
    for k, t in [('date', 'Txn Date'), ('val', 'Value Date'), ('text', 'Description'), ('ref', 'Ref No./Cheque No.')]: d.at(xs[k], t)
    for k, t in [('dr', 'Debit'), ('cr', 'Credit'), ('bal', 'Balance')]: d.at(xs[k], t, True)
    d.y += 14; bal = 420000
    for day, t, ref, amt in SBI:
        bal += amt; t = ('TO TRANSFER-' if amt < 0 else 'BY TRANSFER-') + t + '--' if t.startswith('UPI') else t
        y = d.y; mon = f'{int(day)} Dec'
        for x in (30, 75): d.at(x, mon, y=y); d.at(x, '2026', y=y + 10)
        d.at(300, 'TRANSFER TO 4897', y=y); d.at(300, '690162091', y=y + 10)
        d.at(xs['dr'] if amt < 0 else xs['cr'], money(amt), True); d.at(xs['bal'], money(bal), True)
        for l in wrap(t, 165, 7.5): d.at(125, l); d.y += 10
        d.y = max(d.y, y + 20) + 5
    d.save('sbi_yono.pdf')

CARD = [
 ('02/12/2026', '20:57', 'SWIGGY BANGALORE', 41200, ''), ('05/12/2026', '13:10', 'UPI-CAMPUS CAFE-MUMBAI', 18000, ''),
 ('09/12/2026', '09:00', 'CREDIT CARD PAYMENT (Ref# 1234567890)', 350000, '+'), ('14/12/2026', '18:22', 'BOOKMYSHOW MUMBAI', 96000, ''),
 ('20/12/2026', '11:05', 'AMAZON PAY INDIA PRIVATE LIMITED', 129950, ''), ('21/12/2026', '11:06', 'AMAZON REFUND', 29950, '+'),
]

def hdfc_card():
    d = Doc(size=8)
    for t in ['HDFC Bank Credit Cards', 'Credit Card No. 6529XXXXXXXX7788', 'Billing Period 25 Nov, 2026 - 24 Dec, 2026', 'TOTAL AMOUNT DUE  C2,855.00', 'Domestic Transactions']: d.at(30, t); d.y += 14
    d.at(30, 'DATE & TIME'); d.at(130, 'TRANSACTION DESCRIPTION'); d.at(400, 'REWARDS'); d.at(520, 'AMOUNT', True); d.at(545, 'PI'); d.y += 16
    for day, tm, t, amt, sign in CARD:
        d.at(30, f'{day}| {tm}'); d.at(130, t)
        if not sign: d.at(410, f'+ {amt // 5000}')
        d.at(520, f'{sign + " " if sign else ""}C {money(amt)}', True); d.at(548, 'l'); d.y += 16
    d.y += 10; d.at(30, 'Reward Points Summary'); d.save('hdfc_card.pdf')

def sbi_card():
    d = Doc(size=8)
    for t in ['SBI Card', 'Credit Card Number XXXX XXXX XXXX XX60', 'for Statement Period: 25 Nov 26 to 24 Dec 26']: d.at(30, t); d.y += 14
    d.at(30, 'Date'); d.at(110, 'Transaction Details'); d.at(520, 'Amount ( ` )', True); d.y += 16
    for day, tm, t, amt, sign in CARD:
        dd = f'{day[:2]} Dec 26'; d.at(30, dd); d.at(110, t); d.at(520, money(amt), True); d.at(526, 'C' if sign else 'D'); d.y += 14
    d.save('sbi_card.pdf')

def axis_newest_first():
    d = Doc(size=7.5); xs = dict(dr=390, cr=465, bal=550)
    for t in ['AXIS BANK', 'Statement of Axis Account No : 921010012343344', 'From : 01-12-2026 To : 31-12-2026']: d.at(30, t); d.y += 12
    d.y += 6; d.at(30, 'Tran Date'); d.at(100, 'Particulars')
    for k, t in [('dr', 'Debit'), ('cr', 'Credit'), ('bal', 'Balance')]: d.at(xs[k], t, True)
    d.y += 14; bal = 500000; out = []
    for day, t, amt in [('01', 'UPI/P2M/633512360001/CHAI TAPRI/YES BANK/chai rahul', -4000), ('03', 'UPI/P2A/633712360002/PRIYA SHAH/HDFC BANK/movie', 30000), ('04', 'UPI/P2M/633812360003/METRO/AXIS BANK/UPI', -6000), ('04', 'UPI/P2M/633812360004/METRO/AXIS BANK/UPI', -6000)]:
        bal += amt; out.append((day, t, amt, bal))
    for day, t, amt, b in reversed(out):
        d.at(30, f'{day}-12-2026'); d.at(100, t); d.at(xs['dr'] if amt < 0 else xs['cr'], money(amt), True); d.at(xs['bal'], money(b), True); d.y += 13
    d.save('axis_newest_first.pdf')

def titles_left():
    """Titles on the left of each column, amounts on the right, no balance and
    nothing else that says which way the money went."""
    d = Doc(); d.at(30, 'SOME CO-OPERATIVE BANK', y=50); d.at(30, 'Account No : 50100123454321', y=62); d.y = 100
    for x, t in [(30, 'Date'), (100, 'Particulars'), (330, 'Debit'), (440, 'Credit')]: d.at(x, t)
    d.y += 16
    for day, t, ref, amt in HDFC:
        for k, l in enumerate(wrap(t, 200, 8)):
            if k == 0: d.at(30, day); d.at(432 if amt < 0 else 550, money(amt), True)
            d.at(100, l); d.y += 11
        d.y += 4
    d.save('titles_left.pdf')

def signs_apart():
    """Only a separate minus says it's money out, and every text has the same
    "UPI - " in front."""
    d = Doc(); d.at(30, 'SOME BANK', y=50); d.y = 100
    for x, t in [(30, 'Date'), (100, 'Description'), (400, 'Amount')]: d.at(x, t)
    d.y += 16
    for day, t, ref, amt in HDFC[:9]:
        d.at(30, day); d.at(100, 'UPI - ' + ' '.join(t.split('-')[1:2]).title()); d.at(480, ('- ' if amt < 0 else '') + money(amt), True); d.y += 13
    d.save('signs_apart.pdf')

def upi_app(name='upi_app.pdf', rupee='Rs.', font=None):
    """The way UPI apps print it: no running balance, no year, a note column."""
    d = Doc(); d.at(30, 'UPI Statement for', y=40); d.at(30, "1 DEC'26 - 31 DEC'26", y=52); d.y = 90
    for x, t in [(30, 'Date & Time'), (100, 'Transaction Details'), (290, 'Notes & Tags'), (410, 'Your Account'), (530, 'Amount')]: d.at(x, t)
    d.y += 22
    for day, time, who, vpa, ref, tag, note, acc, amt in [
        ('24 Dec', '7:12 pm', 'Paid to Sharma Dhaba', 'sharmadhaba22@okaxis', '635812360001', '# Food', 'dinner rahul amit', 'HDFC Bank - 4321', -450),
        ('12 Dec', '1:02 PM', 'Received from Rahul Kumar', 'rahul.k@okicici', '634612360002', '# Money Received', '', 'HDFC Bank - 4321', 500),
        ('9 Dec', '10:20 am', 'Paid to Hostel Canteen', 'paytmqr2810@paytm', '634312360004', '# Food', '', 'SBI - 0917', -60),
        ('3 Dec', '9:40 AM', 'Money sent to Priya S', 'priya.s@okaxis', '633712360003', '# Transfers', 'auto', 'SBI - 0917', -1960)]:
        d.at(30, day); d.at(100, who); d.at(290, 'Tag:'); d.at(410, acc); d.at(570, f"{'-' if amt < 0 else '+'} {rupee}{abs(amt):,}", True); d.y += 11
        d.at(30, time); d.at(100, 'UPI ID: ' + vpa + ' on'); d.at(290, tag); d.y += 11
        d.at(100, 'UPI Ref No: ' + ref)
        if note: d.at(290, 'Note: ' + note)
        d.y += 22
    d.at(30, 'For any queries, contact us'); d.save(name)

def picture():
    d = fitz.open(); d.new_page().draw_rect((50, 50, 200, 200), fill=(.5, .5, .5)); d.save(os.path.join(HERE, 'scan.pdf'))

ALL = (hdfc_b, hdfc_a, sbi_email, sbi_yono, hdfc_card, sbi_card, axis_newest_first, titles_left, signs_apart, upi_app, picture)
for f in ALL:
    if len(sys.argv) < 2 or f.__name__ in sys.argv[1:]: f()
