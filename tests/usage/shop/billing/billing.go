// Package billing makes invoices and saves them.
package billing

import (
	"log/slog"

	"shop/invoice"
	"shop/order"
	"shop/retry"
)

type Saver interface {
	SaveInvoice(invoice.Invoice) error
}

// Bill makes the invoice for an order and saves it, with as many attempts as given.
func Bill(store Saver, o order.Order, discount float64, attempts int) (invoice.Invoice, error) {
	var inv invoice.Invoice
	err := retry.Do(attempts, func(attempt int) error {
		inv = invoice.New(o, discount)
		if err := store.SaveInvoice(inv); err != nil {
			slog.Warn("invoice not saved", "number", inv.Number, "attempt", attempt, "error", err)
			return err
		}
		slog.Info("invoice saved", "number", inv.Number, "attempt", attempt, "discount", discount, "total", inv.Total)
		return nil
	})
	return inv, err
}
