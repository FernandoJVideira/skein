// Package retry runs something again when it fails.
package retry

import (
	"math/rand/v2"
	"time"
)

const (
	firstWait = 50 * time.Millisecond
	maxWait   = 2 * time.Second
)

var sleep = time.Sleep // the tests do not wait

// Do calls f until it succeeds, at most the given number of times, and returns the last error. f gets the number of the
// attempt, from 1.
func Do(attempts int, f func(attempt int) error) error {
	var err error
	wait := firstWait
	for attempt := 1; attempt <= attempts; attempt++ {
		if err = f(attempt); err == nil {
			return nil
		}
		if attempt == attempts {
			break
		}
		sleep(wait/2 + rand.N(wait/2))
		wait = min(wait*2, maxWait)
	}
	return err
}
