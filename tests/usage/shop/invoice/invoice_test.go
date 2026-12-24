package invoice

import (
	"testing"

	"shop/order"
)

func TestNew(t *testing.T) {
	o := order.Order{ID: 7, Customer: "Ann", Items: []order.Item{{Name: "Pen", Quantity: 3, Price: 1.20}, {Name: "Book", Quantity: 1, Price: 15.50}}}
	inv := New(o, 10)
	if inv.Number != 7 || inv.Customer != "Ann" || len(inv.Lines) != 2 || inv.Total != 17.19 {
		t.Errorf("got %+v", inv)
	}
}
