package check

import (
	"os"
	"os/exec"
	"strings"
	"testing"
)

func TestRetries(t *testing.T) {
	help, _ := exec.Command("go", "run", "./cmd/shop", "invoice", "make", "--help").CombinedOutput()
	if !strings.Contains(string(help), "tried (default 5)") {
		t.Errorf("the option: %s", help)
	}
	usage, _ := exec.Command("go", "run", "./cmd/shop").CombinedOutput()
	if !strings.Contains(string(usage), "tried 5 times") {
		t.Errorf("the usage text: %s", usage)
	}
	if readme, _ := os.ReadFile("README.md"); !strings.Contains(string(readme), "| `--retries` | `5` |") {
		t.Error("the README")
	}
}
