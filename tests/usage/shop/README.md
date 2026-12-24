# shop

Takes orders and writes invoices, as JSON files in one folder.

```bash
go run ./cmd/shop order add --id 1 --customer Ann --item "Pen:3:1.20" --item "Book:1:15.50"
go run ./cmd/shop invoice make --order 1 --discount 10
go run ./cmd/shop invoice list
```

| Option | Default | |
|---|---|---|
| `--data` | `data` | the folder with the orders and invoices |
| `--discount` | `0` | percent taken off every price of an invoice |
| `--retries` | `3` | how often saving an invoice is tried |

## Packages

- `order`: an order and its items. Prices are decimal numbers, such as `1.20`.
- `invoice`: makes an invoice from an order. Totals are rounded to two decimals.
- `billing`: makes and saves invoices, and tries again when saving fails.
- `storage`: the files, `orders/<id>.json` and `invoices/<number>.json`.
- `retry`: runs something again after a growing wait.
