# Manual walk: the printed code labels (BP-MASTER-10)

The runner checks only that the label route answers 200. What the PDF looks like is checked by a person.

1. Sign in as the tenant administrator of the test tenant. Open the Codes screen.
2. Receive two codes of kind barcode, each a value of at most 20 characters.
3. Select both and press print.
4. Expect one PDF file named code-labels.pdf, with one Code 128 label per code, in the order chosen.
5. Scan a printed label: the scanner reads the same value that was received.
6. Retire the two codes afterwards.
