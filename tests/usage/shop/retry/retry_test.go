package retry

import (
	"errors"
	"testing"
	"time"
)

func TestDo(t *testing.T) {
	var waits []time.Duration
	sleep = func(d time.Duration) { waits = append(waits, d) }
	defer func() { sleep = time.Sleep }()

	calls := 0
	err := Do(5, func(int) error {
		if calls++; calls < 3 {
			return errors.New("busy")
		}
		return nil
	})
	if err != nil || calls != 3 || len(waits) != 2 {
		t.Errorf("%v after %d calls and waits of %v", err, calls, waits)
	}
	if err := Do(2, func(int) error { return errors.New("busy") }); err == nil {
		t.Error("no error after the last attempt")
	}
}
