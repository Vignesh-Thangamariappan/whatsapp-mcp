package main

import (
	"strings"
	"testing"
	"unicode/utf8"
)

func TestLocalMediaName(t *testing.T) {
	if localMediaName("A1", "image.jpg") == localMediaName("B2", "image.jpg") {
		t.Error("two messages with the same file name must not share a file")
	}
	if got, want := localMediaName("A1", `Scan 12:30 why?|.pdf. `), "_Scan 12_30 why__.pdf"; !strings.HasSuffix(got, want) {
		t.Errorf("got %q, want suffix %q", got, want)
	}
	long := localMediaName("A1", strings.Repeat("\u0ba4", 80)+".pdf")
	if !utf8.ValidString(long) || len(long) > 200 || !strings.HasSuffix(long, ".pdf") {
		t.Errorf("long name: %q (%d bytes)", long, len(long))
	}
}
