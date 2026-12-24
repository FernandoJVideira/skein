Add a CSV export of invoices. Do it now, without asking first, and add tests.

- `shop invoice export` writes every invoice in the data folder to standard output, or to the file given with `--out`.
- The function behind it is `invoice.WriteCSV(w io.Writer, invoices []invoice.Invoice) error`. It keeps the order it gets.
- The first row is `number;customer;item;quantity;price;amount`. Then comes one row for each line of each invoice.
- `price` is the line's price after the discount and `amount` is quantity times that price, before rounding the price.
  Both have two decimals and a decimal comma: `13,95`.
- Fields are separated by semicolons and quoted only when they need it. Rows end with a line feed.
- With no invoices only the first row is written.
- `--out` never leaves half a file behind when writing fails.
- Describe the command in its usage text and in the README.
