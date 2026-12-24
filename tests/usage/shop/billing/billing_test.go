package billing

import (
	"errors"
	"testing"

	"shop/invoice"
	"shop/order"
)

type store struct{ fails, saved int }

func (s *store) SaveInvoice(invoice.Invoice) error {
	if s.fails > 0 {
		s.fails--
		return errors.New("disk busy")
	}
	s.saved++
	return nil
}

func TestBillTriesAgain(t *testing.T) {
	o := order.Order{ID: 1, Customer: "Ann", Items: []order.Item{{Name: "Pen", Quantity: 1, Price: 2}}}
	s := &store{fails: 1}
	if _, err := Bill(s, o, 0, 2); err != nil || s.saved != 1 {
		t.Errorf("%v, saved %d times", err, s.saved)
	}
	if _, err := Bill(&store{fails: 2}, o, 0, 2); err == nil {
		t.Error("no error after the last attempt")
	}
}
