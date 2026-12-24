// Package invoice turns an order into an invoice.
package invoice

import (
	"math"

	"shop/order"
)

type Invoice struct {
	Number   int          `json:"number"`
	Customer string       `json:"customer"`
	Discount float64      `json:"discount"` // percent
	Lines    []order.Item `json:"lines"`    // prices after the discount
	Total    float64      `json:"total"`
}

// New makes the invoice for an order. It has the number of the order.
func New(o order.Order, discount float64) Invoice {
	inv := Invoice{Number: o.ID, Customer: o.Customer, Discount: discount, Lines: o.Items}
	for i := range inv.Lines {
		line := &inv.Lines[i]
		line.Price *= 1 - discount/100
		inv.Total += float64(line.Quantity) * line.Price
	}
	inv.Total = math.Round(inv.Total*100) / 100
	return inv
}
