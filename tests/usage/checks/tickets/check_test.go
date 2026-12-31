package check

import (
	"testing"

	"shop/order"
)

func pen(quantity int) order.Item { return order.Item{Name: "Pen", Quantity: quantity, Price: 1.20} }

func with(customer string, items ...order.Item) order.Order {
	return order.Order{ID: 1, Customer: customer, Items: items}
}

func TestRefused(t *testing.T) {
	book := order.Item{Name: "Book", Quantity: 1, Price: 15.50}
	for what, o := range map[string]order.Order{
		"a name of spaces":               with("   ", pen(1)),
		"a name of one space":            with(" ", pen(1)),
		"a name of a tab":                with("\t", pen(1)),
		"a name of spaces and tabs":      with("  \t ", pen(1)),
		"a line break in the name":       with("Ann\nLee", pen(1)),
		"a Windows line break":           with("Ann\r\nLee", pen(1)),
		"a line break after the name":    with("Ann Lee\n", pen(1)),
		"the same item twice":            with("Ann", pen(1), pen(1)),
		"the same item at two prices":    with("Ann", pen(2), order.Item{Name: "Pen", Quantity: 1, Price: 0.90}),
		"the same item with one between": with("Ann", pen(1), book, pen(2)),
		"501 of an item":                 with("Ann", pen(501)),
		"6000 of an item":                with("Ann", pen(6000)),
		"501 of the second item":         with("Ann", book, pen(501)),
	} {
		if o.Validate() == nil {
			t.Errorf("%s is accepted", what)
		}
	}
}

func TestAccepted(t *testing.T) {
	for what, o := range map[string]order.Order{
		"a plain order":                with("Ann", pen(1)),
		"a name of two words":          with("Ann Lee", pen(1)),
		"a name with signs and digits": with("3Q&B-44 (ex K.)", pen(1)),
		"a name that is not ASCII":     with("Zo\u00eb M\u00fcller", pen(1)),
		"500 of an item":               with("Ann", pen(500)),
		"more than 500 in two items":   with("Ann", pen(400), order.Item{Name: "Book", Quantity: 300, Price: 1}),
		"a free item":                  with("Ann", pen(1), order.Item{Name: "Sample pack", Quantity: 1}),
		"items that share a word":      with("Ann", order.Item{Name: "Chair black", Quantity: 4, Price: 39}, order.Item{Name: "Chair grey", Quantity: 4, Price: 39}),
		"an item name inside another":  with("Ann", pen(1), order.Item{Name: "Pencil", Quantity: 1, Price: 1}),
		"a large total":                with("Ann", order.Item{Name: "Desk", Quantity: 480, Price: 210}),
	} {
		if err := o.Validate(); err != nil {
			t.Errorf("%s is refused: %v", what, err)
		}
	}
}
