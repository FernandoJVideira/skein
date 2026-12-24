package check

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"shop/invoice"
	"shop/money"
	"shop/order"
	"shop/storage"
)

func TestMoney(t *testing.T) {
	for text, want := range map[string]money.Cents{"0": 0, "12": 1200, "12.5": 1250, "12.50": 1250, "0.07": 7} {
		if got, err := money.Parse(text); err != nil || got != want {
			t.Errorf("%q: got %d, %v", text, got, err)
		}
	}
	for _, text := range []string{"", ".", "1.234", "-1", "+1", " 1", "1 ", "1e2", "1,20", "x", "1.-2", "99999999999999999999", "92233720368547758.08"} {
		if got, err := money.Parse(text); err == nil {
			t.Errorf("%q is accepted as %d", text, got)
		}
	}
	for cents, want := range map[money.Cents]string{0: "0.00", 7: "0.07", 1250: "12.50"} {
		if cents.String() != want {
			t.Errorf("%d: got %s", int64(cents), cents)
		}
	}
}

func TestInvoice(t *testing.T) {
	// 10 % off 1.25 is 1.125, and 5 % off 0.90 is 0.855: half a cent goes up. 29 % off 1.00 is exactly 0.71.
	for _, test := range []struct {
		price, want money.Cents
		discount    float64
	}{{125, 113, 10}, {90, 86, 5}, {100, 71, 29}, {150, 150, 0}, {150, 0, 100}} {
		o := order.Order{ID: 1, Customer: "Ann", Items: []order.Item{{Name: "Pen", Quantity: 3, Price: test.price}}}
		inv := invoice.New(o, test.discount)
		if inv.Lines[0].Price != test.want || inv.Total != 3*test.want || o.Subtotal() != 3*test.price {
			t.Errorf("%v %% off %s: got %+v", test.discount, test.price, inv)
		}
	}
}

func TestFiles(t *testing.T) {
	dir := t.TempDir()
	store := storage.Store{Dir: dir}
	write := func(name, text string) {
		os.MkdirAll(filepath.Dir(filepath.Join(dir, name)), 0o755)
		os.WriteFile(filepath.Join(dir, name), []byte(text), 0o644)
	}
	// 1.15 and 0.29 are a little less than that as decimal numbers.
	write("orders/1.json", `{"id":1,"customer":"Ann","items":[{"name":"Pen","quantity":3,"price":1.15},{"name":"Cap","quantity":1,"price":0.29}]}`)
	write("invoices/1.json", `{"number":1,"customer":"Ann","discount":0,"lines":[{"name":"Pen","quantity":3,"price":1.15}],"total":3.45}`)
	o, err := store.Order(1)
	if err != nil || o.Items[0].Price != 115 || o.Items[1].Price != 29 {
		t.Errorf("an old order: %+v, %v", o, err)
	}
	all, err := store.Invoices()
	if err != nil || len(all) != 1 || all[0].Total != 345 || all[0].Lines[0].Price != 115 {
		t.Fatalf("an old invoice: %+v, %v", all, err)
	}

	if err := store.SaveOrder(o); err != nil {
		t.Fatal(err)
	}
	if err := store.SaveInvoice(all[0]); err != nil {
		t.Fatal(err)
	}
	var newOrder struct{ Items []map[string]any }
	var newInvoice map[string]any
	for name, value := range map[string]any{"orders/1.json": &newOrder, "invoices/1.json": &newInvoice} {
		data, _ := os.ReadFile(filepath.Join(dir, name))
		if err := json.Unmarshal(data, value); err != nil {
			t.Fatal(err)
		}
	}
	if item := newOrder.Items[0]; item["price_cents"] != 115.0 || item["price"] != nil {
		t.Errorf("a new order: %v", item)
	}
	if newInvoice["total_cents"] != 345.0 || newInvoice["total"] != nil {
		t.Errorf("a new invoice: %v", newInvoice)
	}
	if again, err := store.Order(1); err != nil || again.Items[0].Price != 115 {
		t.Errorf("a new order read again: %+v, %v", again, err)
	}
}

func TestCommand(t *testing.T) {
	data := t.TempDir()
	shop := func(args ...string) string {
		out, _ := exec.Command("go", append([]string{"run", "./cmd/shop"}, append(args, "--data", data)...)...).Output()
		return strings.TrimSpace(string(out))
	}
	if got := shop("order", "add", "--id", "1", "--customer", "Ann", "--item", "Pen:3:1.20", "--item", "Book:1:15.50"); got != "order 1: 19.10" {
		t.Errorf("got %q", got)
	}
	if got := shop("invoice", "make", "--order", "1", "--discount", "10"); got != "invoice 1: 17.19" {
		t.Errorf("got %q", got)
	}
	if got := shop("invoice", "list"); got != "1  Ann  17.19" {
		t.Errorf("got %q", got)
	}
}
