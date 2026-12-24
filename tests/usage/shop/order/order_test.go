package order

import "testing"

func TestParseItem(t *testing.T) {
	item, err := ParseItem("Pen:3:1.20")
	if err != nil || item != (Item{Name: "Pen", Quantity: 3, Price: 1.20}) {
		t.Errorf("got %+v, %v", item, err)
	}
	for _, bad := range []string{"", "Pen", "Pen:0:1", "Pen:1:-1", ":1:1", "Pen:x:1", "Pen:1:x"} {
		if _, err := ParseItem(bad); err == nil {
			t.Errorf("%q is accepted", bad)
		}
	}
}

func TestSubtotal(t *testing.T) {
	o := Order{Items: []Item{{"Pen", 3, 1.5}, {"Book", 1, 15.5}}}
	if got := o.Subtotal(); got != 20 {
		t.Errorf("got %v", got)
	}
}
