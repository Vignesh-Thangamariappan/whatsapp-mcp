package main

import "testing"

func TestLocalMediaName(t *testing.T) {
	if localMediaName("A1", "image.jpg") == localMediaName("B2", "image.jpg") {
		t.Error("two messages with the same file name must not share a file")
	}
	if got, want := localMediaName("A1", `Scan 12:30 why?|.pdf. `), "A1_Scan 12_30 why__.pdf"; got != want {
		t.Errorf("got %q, want %q", got, want)
	}
}
