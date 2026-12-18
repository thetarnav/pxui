package tests

import "core:strings"
import "core:testing"

import px ".."

@(test)
test_element_display_formats_the_supplied_element :: proc (t: ^testing.T) {
	scope_layout_test({100, 100})

	target: ^px.Element
	{px.panel(123)
		target = px.element_curr()
	}
	{px.panel(456)
		standalone := target^
		standalone.handle = {}
		text, ok := px.element_display_string(&standalone, context.temp_allocator)
		testing.expect(t, ok)
		testing.expect(t, strings.contains(text, "id=123"))
		testing.expect(t, !strings.contains(text, "id=456"))
	}
	px.frame_end()
}
