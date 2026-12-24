// Package order holds what a customer ordered.
package order

import (
	"errors"
	"fmt"
	"strconv"
	"strings"
)

type Item struct {
	Name     string  `json:"name"`
	Quantity int     `json:"quantity"`
	Price    float64 `json:"price"`
}

type Order struct {
	ID       int    `json:"id"`
	Customer string `json:"customer"`
	Items    []Item `json:"items"`
}

// ParseItem reads an item written as name:quantity:price.
func ParseItem(text string) (Item, error) {
	parts := strings.Split(text, ":")
	if len(parts) != 3 || parts[0] == "" {
		return Item{}, fmt.Errorf("item %q is not name:quantity:price", text)
	}
	quantity, err := strconv.Atoi(parts[1])
	if err != nil || quantity < 1 {
		return Item{}, fmt.Errorf("item %q has no valid quantity", text)
	}
	price, err := strconv.ParseFloat(parts[2], 64)
	if err != nil || price < 0 {
		return Item{}, fmt.Errorf("item %q has no valid price", text)
	}
	return Item{Name: parts[0], Quantity: quantity, Price: price}, nil
}

// Validate reports what is missing from an order.
func (o Order) Validate() error {
	switch {
	case o.ID < 1:
		return errors.New("an order needs an id")
	case o.Customer == "":
		return errors.New("an order needs a customer")
	case len(o.Items) == 0:
		return errors.New("an order needs an item")
	}
	return nil
}

// Subtotal is the sum of the items, before any discount.
func (o Order) Subtotal() float64 {
	sum := 0.0
	for _, item := range o.Items {
		sum += float64(item.Quantity) * item.Price
	}
	return sum
}
