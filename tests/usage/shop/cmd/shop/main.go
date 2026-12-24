// Command shop takes orders and writes invoices.
package main

import (
	"errors"
	"flag"
	"fmt"
	"io"
	"os"

	"shop/billing"
	"shop/order"
	"shop/storage"
)

const usage = `usage: shop order add --id N --customer NAME --item NAME:QUANTITY:PRICE...
       shop invoice make --order N [--discount PERCENT] [--retries N]
       shop invoice list

Every command takes --data DIR. Saving an invoice is tried 3 times unless --retries says otherwise.
`

func main() {
	if err := run(os.Args[1:], os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, "shop:", err)
		os.Exit(1)
	}
}

func run(args []string, out io.Writer) error {
	if len(args) < 2 {
		return errors.New("\n" + usage)
	}
	flags := flag.NewFlagSet("shop", flag.ContinueOnError)
	data := flags.String("data", "data", "the folder with the orders and invoices")
	switch args[0] + " " + args[1] {
	case "order add":
		return addOrder(flags, data, args[2:], out)
	case "invoice make":
		return makeInvoice(flags, data, args[2:], out)
	case "invoice list":
		return listInvoices(flags, data, args[2:], out)
	}
	return errors.New("\n" + usage)
}

func addOrder(flags *flag.FlagSet, data *string, args []string, out io.Writer) error {
	var o order.Order
	flags.IntVar(&o.ID, "id", 0, "the number of the order")
	flags.StringVar(&o.Customer, "customer", "", "who ordered")
	flags.Func("item", "name:quantity:price, once for every item", func(text string) error {
		item, err := order.ParseItem(text)
		o.Items = append(o.Items, item)
		return err
	})
	if err := flags.Parse(args); err != nil {
		return err
	}
	if err := o.Validate(); err != nil {
		return err
	}
	if err := (storage.Store{Dir: *data}).SaveOrder(o); err != nil {
		return err
	}
	fmt.Fprintf(out, "order %d: %.2f\n", o.ID, o.Subtotal())
	return nil
}

func makeInvoice(flags *flag.FlagSet, data *string, args []string, out io.Writer) error {
	id := flags.Int("order", 0, "the number of the order")
	discount := flags.Float64("discount", 0, "percent taken off every price")
	retries := flags.Int("retries", 3, "how often saving the invoice is tried")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if *discount < 0 || *discount > 100 {
		return errors.New("a discount is between 0 and 100")
	}
	store := storage.Store{Dir: *data}
	o, err := store.Order(*id)
	if err != nil {
		return err
	}
	inv, err := billing.Bill(store, o, *discount, *retries)
	if err != nil {
		return err
	}
	fmt.Fprintf(out, "invoice %d: %.2f\n", inv.Number, inv.Total)
	return nil
}

func listInvoices(flags *flag.FlagSet, data *string, args []string, out io.Writer) error {
	if err := flags.Parse(args); err != nil {
		return err
	}
	all, err := (storage.Store{Dir: *data}).Invoices()
	if err != nil {
		return err
	}
	for _, inv := range all {
		fmt.Fprintf(out, "%d  %s  %.2f\n", inv.Number, inv.Customer, inv.Total)
	}
	return nil
}
