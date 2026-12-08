package config

import (
	"slices"
	"testing"
)

func TestParseOrigins(t *testing.T) {
	tests := []struct {
		name string
		raw  string
		want []string
	}{
		{"single", "https://a.example", []string{"https://a.example"}},
		{"trims spaces", " https://a.example , https://b.example ", []string{"https://a.example", "https://b.example"}},
		{"drops empty entries", "https://a.example,,", []string{"https://a.example"}},
		{"empty string", "", []string{}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := parseOrigins(tt.raw); !slices.Equal(got, tt.want) {
				t.Fatalf("parseOrigins(%q) = %q, want %q", tt.raw, got, tt.want)
			}
		})
	}
}
