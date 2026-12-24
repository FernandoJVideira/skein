Change money from decimal numbers to whole cents in the whole project. Do it now, without asking first, and update the tests and the README.

- A new package `money` has `type Cents int64`, `func Parse(text string) (Cents, error)` and `func (c Cents) String() string`. `Parse` takes `12`, `12.5` and `12.50`, and refuses everything else: more than two decimals, signs, spaces, exponents, and amounts that do not fit. `String` gives `12.50`.
- `order.Item.Price`, `order.Order.Subtotal()`, `invoice.Line.Price` and `invoice.Invoice.Total` are `money.Cents`. Apart from that, the existing functions keep their parameters and results.
- The price of an invoice line is the item's price after the discount, rounded to a whole cent, with half a cent rounded up. The total is the sum of quantity times that price.
- In the JSON files these values are whole numbers named `price_cents` and `total_cents`. Files written before the change, with the decimal numbers `price` and `total`, can still be read. Their prices are rounded to whole cents, and an old invoice keeps its total.
- The command takes and prints prices as before: `Pen:3:1.20`, `invoice 1: 17.19`.
