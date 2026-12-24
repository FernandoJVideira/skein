package check

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"shop/invoice"
	"shop/order"
)

const first = "number;customer;item;quantity;price;amount\n"

func TestWriteCSV(t *testing.T) {
	pen := order.Item{Name: `Pen; "blue"`, Quantity: 3, Price: 1.16}
	book := order.Item{Name: "Book, big", Quantity: 1, Price: 15.5}
	all := []invoice.Invoice{
		invoice.New(order.Order{ID: 9, Customer: "Ann", Items: []order.Item{pen, book}}, 10),
		invoice.New(order.Order{ID: 2, Customer: "Bo", Items: []order.Item{book}}, 0),
	}
	want := first + "9;Ann;\"Pen; \"\"blue\"\"\";3;1,04;3,13\n9;Ann;Book, big;1;13,95;13,95\n2;Bo;Book, big;1;15,50;15,50\n"
	var got strings.Builder
	if err := invoice.WriteCSV(&got, all); err != nil || got.String() != want {
		t.Errorf("%v, got\n%swant\n%s", err, got.String(), want)
	}
	got.Reset()
	if err := invoice.WriteCSV(&got, nil); err != nil || got.String() != first {
		t.Errorf("no invoices: %v, got %q", err, got.String())
	}
	if err := invoice.WriteCSV(broken{}, all); err == nil {
		t.Error("a failed write is no error")
	}
}

type broken struct{}

func (broken) Write([]byte) (int, error) { return 0, errors.New("full") }

func TestCommand(t *testing.T) {
	data := t.TempDir()
	shop := func(args ...string) string {
		t.Helper()
		out, err := exec.Command("go", append([]string{"run", "./cmd/shop"}, append(args, "--data", data)...)...).Output()
		if err != nil {
			t.Fatalf("%v: %v", args, err)
		}
		return string(out)
	}
	shop("order", "add", "--id", "1", "--customer", "Ann", "--item", "Pen:2:1.50")
	shop("invoice", "make", "--order", "1")
	want := first + "1;Ann;Pen;2;1,50;3,00\n"
	if got := shop("invoice", "export"); got != want {
		t.Errorf("got %q", got)
	}
	file := filepath.Join(t.TempDir(), "out.csv")
	shop("invoice", "export", "--out", file)
	if got, _ := os.ReadFile(file); string(got) != want {
		t.Errorf("the file has %q", got)
	}
	if left, _ := os.ReadDir(filepath.Dir(file)); len(left) != 1 {
		t.Errorf("left behind: %v", left)
	}
}
