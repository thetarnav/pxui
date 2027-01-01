package pxui

@require import "core:slice"
@require import hm "core:container/handle_map"

@private Match_Fallback :: enum {scan, sorted, hash_index}
@private MATCH_FALLBACK :: #config(PXUI_MATCH_FALLBACK, Match_Fallback.hash_index)

when MATCH_FALLBACK == .scan {
	@private Match_Fallback_State :: struct {}
} else when MATCH_FALLBACK == .sorted {
	@private SORTED_MISS_BUDGET :: 8
	#assert(ELEMENT_CAPACITY <= max(u16))

	@private Sorted_Window :: struct {start: int, count: u16, misses: u8, indexed: bool}
	@private Sorted_Entry :: struct {key: Element_Key, handle: Element_Handle, head, end: u16}
	@private Match_Fallback_State :: struct {
		windows: [ELEMENT_CAPACITY]Sorted_Window,
		entries: [dynamic]Sorted_Entry,
	}

	@private
	_match_child_fallback :: proc (parent, first: Element_Handle, key: Element_Key) -> ^Element {
		window := &ctx.match_fallback.windows[parent.idx]
		if !window.indexed {
			window.misses += 1
			if window.misses < SORTED_MISS_BUDGET {
				next := first
				for child in element_get(next) {
					if ctx.element_keys[next.idx] == key && !child._found do return child
					next = child.last_frame.next
				}
				return nil
			}
			_match_sorted_build(window, first)
		}

		entries := ctx.match_fallback.entries[window.start:window.start+int(window.count)]

		i, found := slice.binary_search_by(entries, key, proc (entry: Sorted_Entry, key: Element_Key) -> slice.Ordering {
			order := _match_key_compare(entry.key, key)
			// Only the run head matches; later duplicates sort after the lookup key.
			return .Greater if order == .Equal && entry.end == 0 else order
		})
		if !found do return nil

		run := &entries[i]
		for run.head < run.end {
			handle := entries[run.head].handle
			run.head += 1
			child := element_get(handle) or_continue
			if !child._found do return child
		}
		return nil
	}

	@private
	_match_key_compare :: #force_inline proc (a, b: Element_Key) -> slice.Ordering {
		if a.type != b.type do return slice.cmp(transmute(u64)a.type, transmute(u64)b.type)
		return slice.cmp(a.user, b.user)
	}

	@private
	_match_sorted_build :: proc (window: ^Sorted_Window, first: Element_Handle) {
		state := &ctx.match_fallback
		start := len(state.entries)
		if start == 0 {
			// The shared buffer can serve several parents in one frame. Use
			// the live element count as an estimate without walking the tree.
			estimate := int(hm.len(ctx.elements))
			if state.entries == nil {
				state.entries = make([dynamic]Sorted_Entry, 0, estimate, ctx.allocator)
			} else if estimate > cap(state.entries) {
				reserve(&state.entries, estimate)
			}
		}
		next := first
		for child in element_get(next) {
			if !child._found do append(&state.entries, Sorted_Entry{key=ctx.element_keys[next.idx], handle=child.handle})
			next = child.last_frame.next
		}
		entries := state.entries[start:]
		// The stable sort preserves old sibling order among duplicate keys.
		slice.sort_by_cmp_constant(entries, proc (a, b: Sorted_Entry) -> slice.Ordering {return _match_key_compare(a.key, b.key)})
		for i := 0; i < len(entries); {
			j := i + 1
			for j < len(entries) && entries[j].key == entries[i].key {
				j += 1
			}
			entries[i].head, entries[i].end = u16(i), u16(j)
			i = j
		}
		window.start, window.count, window.indexed = start, u16(len(entries)), true
	}
} else when MATCH_FALLBACK == .hash_index {
	@private HASH_PROBE_BUDGET :: 768
	@private HASH_INDEXED :: 0xffff
	#assert(ELEMENT_CAPACITY + HASH_PROBE_BUDGET < HASH_INDEXED)

	@private Hash_Key :: struct {parent: Element_Handle, element: Element_Key}
	@private Hash_Entry :: struct {handle: Element_Handle, next: u32}
	@private Match_Fallback_State :: struct {
		work:    [ELEMENT_CAPACITY]u16,
		index:   map[Hash_Key]u32,
		entries: [dynamic]Hash_Entry,
	}

	@private
	_match_child_fallback :: proc (parent, first: Element_Handle, key: Element_Key) -> ^Element {
		state := &ctx.match_fallback
		work := &state.work[parent.idx]
		if work^ < HASH_PROBE_BUDGET {
			next := first
			probes: u16
			for child in element_get(next) {
				if ctx.element_keys[next.idx] == key && !child._found {
					work^ = min(work^ + probes, HASH_PROBE_BUDGET)
					return child
				}
				probes += 1
				next = child.last_frame.next
			}
			work^ = min(work^ + probes, HASH_PROBE_BUDGET)
			return nil
		}
		if work^ != HASH_INDEXED {
			_match_hash_build(parent, first)
			work^ = HASH_INDEXED
		}

		hash_key := Hash_Key{parent, key}
		entry, exists := state.index[hash_key]
		if !exists || entry == 0 do return nil
		for entry != 0 {
			node := state.entries[entry-1]
			entry = node.next
			// The cursor and memo replay can both claim indexed children.
			if child, ok := element_get(node.handle); ok && !child._found {
				state.index[hash_key] = entry
				return child
			}
		}
		state.index[hash_key] = 0
		return nil
	}

	@private
	_match_hash_build :: proc (parent, first: Element_Handle) {
		state := &ctx.match_fallback
		start := len(state.entries)
		if start == 0 {
			estimate := int(hm.len(ctx.elements))
			// Reserve buckets for the runtime's 75% maximum load factor.
			buckets := estimate * 4 / 3 + 1
			if state.index == nil {
				state.index = make(map[Hash_Key]u32, buckets, ctx.allocator)
				state.entries = make([dynamic]Hash_Entry, 0, estimate, ctx.allocator)
			} else {
				if buckets > cap(state.index) do reserve(&state.index, buckets)
				if estimate > cap(state.entries) do reserve(&state.entries, estimate)
			}
		}
		next := first
		for child in element_get(next) {
			if !child._found do append(&state.entries, Hash_Entry{handle=child.handle})
			next = child.last_frame.next
		}
		// Prepend in reverse order so duplicate keys behave like the linear scan.
		#reverse for &entry, i in state.entries[start:] {
			child := element_get_assert(entry.handle)
			key := Hash_Key{parent, ctx.element_keys[child.handle.idx]}
			entry.next = state.index[key]
			state.index[key] = u32(start + i + 1)
		}
	}
}

@private
_match_fallback_reset :: proc () {
	when MATCH_FALLBACK == .hash_index {
		ctx.match_fallback.work = {}
		if len(ctx.match_fallback.entries) > 0 {
			clear(&ctx.match_fallback.index)
			clear(&ctx.match_fallback.entries)
		}
	} else when MATCH_FALLBACK == .sorted {
		ctx.match_fallback.windows = {}
		clear(&ctx.match_fallback.entries)
	}
}

@private
_match_fallback_reset_parent :: #force_inline proc (idx: u32) {
	when MATCH_FALLBACK == .hash_index {
		ctx.match_fallback.work[idx] = 0
	} else when MATCH_FALLBACK == .sorted {
		ctx.match_fallback.windows[idx] = {}
	}
}

@private
_match_fallback_shutdown :: proc () {
	when MATCH_FALLBACK == .hash_index do delete(ctx.match_fallback.index)
	when MATCH_FALLBACK != .scan do delete(ctx.match_fallback.entries)
}
