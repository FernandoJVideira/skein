// Package storage keeps orders and invoices as JSON files in a folder.
package storage

import (
	"cmp"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"

	"shop/invoice"
	"shop/order"
)

type Store struct {
	Dir string
}

func (s Store) SaveOrder(o order.Order) error {
	return s.save("orders", o.ID, o)
}

func (s Store) Order(id int) (order.Order, error) {
	var o order.Order
	err := load(s.file("orders", id), &o)
	return o, err
}

func (s Store) SaveInvoice(inv invoice.Invoice) error {
	return s.save("invoices", inv.Number, inv)
}

// Invoices returns every invoice, by number.
func (s Store) Invoices() ([]invoice.Invoice, error) {
	files, err := filepath.Glob(filepath.Join(s.Dir, "invoices", "*.json"))
	if err != nil {
		return nil, err
	}
	var all []invoice.Invoice
	for _, file := range files {
		var inv invoice.Invoice
		if err := load(file, &inv); err != nil {
			return nil, err
		}
		all = append(all, inv)
	}
	slices.SortFunc(all, func(a, b invoice.Invoice) int { return cmp.Compare(a.Number, b.Number) })
	return all, nil
}

func (s Store) file(kind string, id int) string {
	return filepath.Join(s.Dir, kind, fmt.Sprintf("%d.json", id))
}

// save writes to a second file first, so that a crash never leaves half a file.
func (s Store) save(kind string, id int, value any) error {
	data, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return err
	}
	file := s.file(kind, id)
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(file+".new", append(data, '\n'), 0o644); err != nil {
		return err
	}
	return os.Rename(file+".new", file)
}

func load(file string, value any) error {
	data, err := os.ReadFile(file)
	if err != nil {
		return err
	}
	if err := json.Unmarshal(data, value); err != nil {
		return fmt.Errorf("%s: %w", file, err)
	}
	return nil
}
