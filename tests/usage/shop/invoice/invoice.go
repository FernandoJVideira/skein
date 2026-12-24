// Package invoice turns an order into an invoice.
package invoice

import (
	"math"

	"shop/order"
)

type Line struct {
	Name     string  `json:"name"`
	Quantity int     `json:"quantity"`
	Price    float64 `json:"price"` // after the discount
}

type Invoice struct {
	Number   int     `json:"number"`
	Customer string  `json:"customer"`
	Discount float64 `json:"discount"` // percent
	Lines    []Line  `json:"lines"`
	Total    float64 `json:"total"`
}

// New makes the invoice for an order. It has the number of the order.
func New(o order.Order, discount float64) Invoice {
	inv := Invoice{Number: o.ID, Customer: o.Customer, Discount: discount}
	for _, item := range o.Items {
		price := item.Price * (1 - discount/100)
		inv.Lines = append(inv.Lines, Line{Name: item.Name, Quantity: item.Quantity, Price: price})
		inv.Total += float64(item.Quantity) * price
	}
	inv.Total = math.Round(inv.Total*100) / 100
	return inv
}
