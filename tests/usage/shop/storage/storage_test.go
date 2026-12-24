package storage

import (
	"reflect"
	"testing"

	"shop/invoice"
	"shop/order"
)

func TestRoundTrip(t *testing.T) {
	s := Store{Dir: t.TempDir()}
	o := order.Order{ID: 3, Customer: "Ann", Items: []order.Item{{Name: "Pen", Quantity: 2, Price: 1.25}}}
	if err := s.SaveOrder(o); err != nil {
		t.Fatal(err)
	}
	if got, err := s.Order(3); err != nil || !reflect.DeepEqual(got, o) {
		t.Errorf("got %+v, %v", got, err)
	}
	for _, number := range []int{10, 9} {
		o.ID = number
		if err := s.SaveInvoice(invoice.New(o, 0)); err != nil {
			t.Fatal(err)
		}
	}
	if all, err := s.Invoices(); err != nil || len(all) != 2 || all[0].Number != 9 {
		t.Errorf("got %+v, %v", all, err)
	}
}
