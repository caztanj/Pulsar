#scope_module

compile_byte_automaton :: (root: *Expression_Node, capture_count: int, reversed: bool, allocator: Allocator) -> Byte_Automaton {
    builder: Byte_Automaton_Builder;
    builder.allocator = allocator;
    builder.states.allocator = allocator;
    builder.reversed = reversed;

    fragment := build_automaton_fragment(*builder, root);
    match_state := add_automaton_state(*builder, .MATCH);
    patch_fragment(*builder, fragment.exit_patches, match_state);

    automaton: Byte_Automaton;
    automaton.states = builder.states;
    automaton.start_state = fragment.start_state;
    automaton.capture_count = capture_count;
    automaton.reversed = reversed;
    compute_byte_equivalence_classes(*automaton);
    return automaton;
}

compile_one_pass_automaton :: (automaton: *Byte_Automaton, allocator: Allocator) -> One_Pass_Automaton, bool {
    result: One_Pass_Automaton;
    if automaton.capture_count > 31 return result, false;
    if automaton.states.count > 256 return result, false;
    if automaton.class_count > 64 return result, false;

    slot_count := (automaton.capture_count + 1) * 2;
    if slot_count > 32 return result, false;

    result.byte_classes = automaton.byte_classes;
    result.class_count = automaton.class_count;
    result.stride = automaton.class_count;
    result.capture_count = automaton.capture_count;
    result.state_transitions = NewArray(automaton.states.count * automaton.class_count, One_Pass_Transition,, allocator);
    result.state_match_slot_masks = NewArray(automaton.states.count, u32,, allocator);
    result.state_can_match = NewArray(automaton.states.count, bool,, allocator);

    closure_states: [..] s32;
    closure_states.allocator = temp;
    closure_masks: [..] u32;
    closure_masks.allocator = temp;

    work_queue: [..] s32;
    work_queue.allocator = temp;
    state_map := NewArray(automaton.states.count, s32,, temp);
    for 0..automaton.states.count-1 state_map[it] = -1;

    visited_epsilon := NewArray(automaton.states.count, int,, temp);
    epsilon_generation := 0;

    next_one_pass_state: s32 = 0;
    state_map[automaton.start_state] = next_one_pass_state;
    next_one_pass_state += 1;
    array_add(*work_queue, automaton.start_state);

    queue_index := 0;
    while queue_index < work_queue.count {
        automaton_state := work_queue[queue_index];
        one_pass_state := state_map[automaton_state];
        queue_index += 1;

        closure_states.count = 0;
        closure_masks.count = 0;
        epsilon_generation += 1;
        if !collect_one_pass_epsilon(automaton, automaton_state, 0, visited_epsilon, epsilon_generation, *closure_states, *closure_masks) {
            return .{}, false;
        }

        match_count := 0;
        for closure_index: 0..closure_states.count-1 {
            candidate := automaton.states[closure_states[closure_index]];
            if candidate.kind == .MATCH {
                match_count += 1;
                if match_count > 1 return .{}, false;
                result.state_can_match[one_pass_state] = true;
                result.state_match_slot_masks[one_pass_state] = closure_masks[closure_index];
            }
        }

        row_offset := cast(int) one_pass_state * result.stride;
        for class_index: 0..automaton.class_count-1 {
            representative := automaton.class_representatives[class_index];
            found_transition := false;
            target_automaton_state: s32 = -1;
            transition_mask: u32 = 0;

            for closure_index: 0..closure_states.count-1 {
                candidate := automaton.states[closure_states[closure_index]];
                if candidate.kind == .BYTE_RANGE && representative >= candidate.range_low && representative <= candidate.range_high {
                    if found_transition && target_automaton_state != candidate.first_target {
                        return .{}, false;
                    }
                    if found_transition && transition_mask != closure_masks[closure_index] {
                        return .{}, false;
                    }
                    found_transition = true;
                    target_automaton_state = candidate.first_target;
                    transition_mask = closure_masks[closure_index];
                }
            }

            if found_transition {
                mapped := state_map[target_automaton_state];
                if mapped == -1 {
                    mapped = next_one_pass_state;
                    next_one_pass_state += 1;
                    state_map[target_automaton_state] = mapped;
                    array_add(*work_queue, target_automaton_state);
                }
                result.state_transitions[row_offset + class_index] = .{
                    next_state = mapped,
                    slot_mask = transition_mask,
                    valid = true,
                };
            }
        }
    }

    result.state_count = cast(int) next_one_pass_state;
    result.enabled = true;
    return result, true;
}

run_one_pass_captures :: (automaton: *One_Pass_Automaton, input: string, match_start: int, match_end: int, captures: [] RegExp_Span) -> bool #no_abc {
    for 0..captures.count-1 captures.data[it] = .{};
    if captures.count > 0 {
        captures.data[0].start = match_start;
        captures.data[0].end = match_end;
        captures.data[0].matched = true;
    }

    current_state: s32 = 0;
    cursor := match_start;
    stride := automaton.stride;

    while cursor < match_end {
        byte_value := input.data[cursor];
        class_index := cast(int) automaton.byte_classes[byte_value];
        transition := automaton.state_transitions.data[cast(int) current_state * stride + class_index];
        if !transition.valid return false;
        apply_one_pass_slot_mask(transition.slot_mask, cursor, captures);
        current_state = transition.next_state;
        cursor += 1;
    }

    if !automaton.state_can_match.data[current_state] return false;
    apply_one_pass_slot_mask(automaton.state_match_slot_masks.data[current_state], match_end, captures);
    return true;
}

init_deterministic_cache :: (cache: *Deterministic_Automaton_Cache, automaton: *Byte_Automaton) {
    cache.automaton = automaton;
    cache.stride = next_power_of_two(max(automaton.class_count, 1));
    cache.stride_shift = 0;
    working_stride := cache.stride;
    while working_stride > 1 {
        working_stride >>= 1;
        cache.stride_shift += 1;
    }
    cache.state_count = 3;
    cache.flush_count = 0;
    cache.disabled = false;

    initial_capacity := 64;
    array_resize(*cache.transitions, initial_capacity * cache.stride, initialize = true);
    array_resize(*cache.state_set_offsets, initial_capacity, initialize = true);
    array_resize(*cache.state_set_lengths, initial_capacity, initialize = true);
    cache.state_set_storage.count = 0;

    cache.visited_generation = NewArray(automaton.states.count, int);
    cache.current_generation = 0;

    cache.start_state_id = build_start_state(cache);
    cache.initialized = true;
}

deinit_deterministic_cache :: (cache: *Deterministic_Automaton_Cache) {
    if !cache.initialized return;
    array_reset(*cache.transitions);
    array_reset(*cache.state_set_offsets);
    array_reset(*cache.state_set_lengths);
    array_reset(*cache.state_set_storage);
    deinit(*cache.state_lookup_table);
    array_reset(*cache.visited_generation);
    cache.initialized = false;
}

run_lazy_deterministic_forward :: (cache: *Deterministic_Automaton_Cache, prefilter: *RegExp_Prefilter, input: string, start_index: int, anchored: bool, stop_on_first_match: bool) -> found: bool, match_end: int, failed_cache: bool #no_abc {
    if cache.disabled return false, 0, true;

    current_state := cache.start_state_id;
    start_state_id := cache.start_state_id;
    stride_shift := cache.stride_shift;
    byte_classes := cache.automaton.byte_classes.data;

    has_match := false;
    last_match_end := start_index;

    if (current_state & MATCH_FLAG_BIT) != 0 {
        if stop_on_first_match return true, start_index, false;
        has_match = true;
        last_match_end = start_index;
    }

    cursor := start_index;
    count := input.count;

    while cursor < count {
        if !anchored && !has_match && current_state == start_state_id && prefilter && prefilter.kind != .NONE {
            candidate := prefilter_find_candidate(prefilter, input, cursor);
            if candidate == -1 return false, 0, false;
            cursor = candidate;
            if cursor >= count break;
        }

        byte_value := input.data[cursor];
        class_index := cast(u32) byte_classes[byte_value];
        state_index := current_state & STATE_INDEX_MASK;
        next_state := cache.transitions.data[(state_index << stride_shift) | class_index];

        if next_state == UNKNOWN_STATE {
            computed, cache_failed := compute_next_deterministic_state(cache, state_index, class_index, !anchored && !has_match);
            if cache_failed return false, 0, true;
            next_state = computed;
        }

        cursor += 1;

        if (next_state & MATCH_FLAG_BIT) != 0 {
            if stop_on_first_match return true, cursor, false;
            has_match = true;
            last_match_end = cursor;
        } else if next_state == DEAD_STATE {
            if has_match return true, last_match_end, false;
            if anchored return false, 0, false;
            current_state = start_state_id;
            continue;
        }

        current_state = next_state;
    }

    if has_match return true, last_match_end, false;
    return false, 0, false;
}

run_lazy_deterministic_reverse :: (cache: *Deterministic_Automaton_Cache, input: string, match_end: int, earliest_start: int) -> match_start: int, failed_cache: bool #no_abc {
    if cache.disabled return earliest_start, true;

    current_state := cache.start_state_id;
    stride_shift := cache.stride_shift;
    byte_classes := cache.automaton.byte_classes.data;
    last_match_start := match_end;

    cursor := match_end;
    while cursor > earliest_start {
        cursor -= 1;
        byte_value := input.data[cursor];
        class_index := cast(u32) byte_classes[byte_value];
        state_index := current_state & STATE_INDEX_MASK;
        next_state := cache.transitions.data[(state_index << stride_shift) | class_index];

        if next_state == UNKNOWN_STATE {
            computed, cache_failed := compute_next_deterministic_state(cache, state_index, class_index, false);
            if cache_failed return earliest_start, true;
            next_state = computed;
        }

        if (next_state & MATCH_FLAG_BIT) != 0 {
            last_match_start = cursor;
        } else if next_state == DEAD_STATE {
            break;
        }

        current_state = next_state;
    }

    return last_match_start, false;
}

Byte_Automaton_State_Kind :: enum u8 {
    MATCH;
    EPSILON;
    SPLIT;
    BYTE_RANGE;
    SAVE_CAPTURE_START;
    SAVE_CAPTURE_END;
}

Byte_Automaton_State :: struct {
    kind: Byte_Automaton_State_Kind;
    range_low: u8;
    range_high: u8;
    capture_index: s32;
    first_target: s32 = -1;
    second_target: s32 = -1;
}

Byte_Automaton :: struct {
    states: [] Byte_Automaton_State;
    start_state: s32;
    byte_classes: [256] u8;
    class_representatives: [256] u8;
    class_count: int;
    capture_count: int;
    reversed: bool;
}

One_Pass_Transition :: struct {
    next_state: s32;
    slot_mask: u32;
    valid: bool;
}

One_Pass_Automaton :: struct {
    enabled: bool;
    byte_classes: [256] u8;
    class_count: int;
    stride: int;
    state_count: int;
    capture_count: int;
    state_transitions: [] One_Pass_Transition;
    state_match_slot_masks: [] u32;
    state_can_match: [] bool;
}

Deterministic_Automaton_Cache :: struct {
    initialized: bool;
    disabled: bool;
    automaton: *Byte_Automaton;
    transitions: [..] u32;
    state_set_offsets: [..] int;
    state_set_lengths: [..] int;
    state_set_storage: [..] s32;
    state_lookup_table: Table(u64, s32);
    visited_generation: [] int;
    current_generation: int;
    stride: int;
    stride_shift: int;
    state_count: u32;
    start_state_id: u32;
    flush_count: int;
}

UNKNOWN_STATE :: cast(u32) 0;
DEAD_STATE :: cast(u32) 1;
MATCH_FLAG_BIT :: cast(u32) 0x8000_0000;
STATE_INDEX_MASK :: cast(u32) 0x7FFF_FFFF;
MAXIMUM_CACHE_BYTES :: 512 * 1024;
MAXIMUM_CACHE_FLUSHES :: 3;

#scope_file

Byte_Automaton_Builder :: struct {
    allocator: Allocator;
    states: [..] Byte_Automaton_State;
    reversed: bool;
}

Automaton_Fragment :: struct {
    start_state: s32;
    exit_patches: [..] s32;
}

add_automaton_state :: (builder: *Byte_Automaton_Builder, kind: Byte_Automaton_State_Kind) -> s32 {
    index := cast(s32) builder.states.count;
    state: Byte_Automaton_State;
    state.kind = kind;
    array_add(*builder.states, state);
    return index;
}

make_fragment :: (start_state: s32, first_patch: s32) -> Automaton_Fragment {
    fragment: Automaton_Fragment;
    fragment.start_state = start_state;
    fragment.exit_patches.allocator = temp;
    array_add(*fragment.exit_patches, first_patch);
    return fragment;
}

patch_fragment :: (builder: *Byte_Automaton_Builder, patches: [] s32, target_state: s32) {
    for patches {
        state := *builder.states[it];
        if state.kind == .SPLIT {
            if state.second_target == -1 {
                state.second_target = target_state;
            } else if state.first_target == -1 {
                state.first_target = target_state;
            }
        } else {
            state.first_target = target_state;
        }
    }
}

build_automaton_fragment :: (builder: *Byte_Automaton_Builder, node: *Expression_Node) -> Automaton_Fragment {
    if !node {
        state := add_automaton_state(builder, .EPSILON);
        return make_fragment(state, state);
    }

    if #complete node.kind == {
        case .EMPTY; #through;
        case .ASSERTION; #through;
        case .BACKREFERENCE; #through;
        case .LOOKAROUND;
            state := add_automaton_state(builder, .EPSILON);
            return make_fragment(state, state);

        case .LITERAL;
            literal := node.literal;
            if literal.count == 0 {
                state := add_automaton_state(builder, .EPSILON);
                return make_fragment(state, state);
            }
            first_state: s32 = -1;
            previous_state: s32 = -1;
            if builder.reversed {
                for < index: 0..literal.count-1 {
                    byte_state := add_automaton_state(builder, .BYTE_RANGE);
                    builder.states[byte_state].range_low = literal.data[index];
                    builder.states[byte_state].range_high = literal.data[index];
                    if first_state == -1 first_state = byte_state;
                    if previous_state != -1 builder.states[previous_state].first_target = byte_state;
                    previous_state = byte_state;
                }
            } else {
                for index: 0..literal.count-1 {
                    byte_state := add_automaton_state(builder, .BYTE_RANGE);
                    builder.states[byte_state].range_low = literal.data[index];
                    builder.states[byte_state].range_high = literal.data[index];
                    if first_state == -1 first_state = byte_state;
                    if previous_state != -1 builder.states[previous_state].first_target = byte_state;
                    previous_state = byte_state;
                }
            }
            return make_fragment(first_state, previous_state);

        case .CHARACTER_CLASS;
            return build_utf8_ranges_fragment(builder, node.ranges);

        case .ANY_CHARACTER;
            ranges: [..] Codepoint_Range;
            ranges.allocator = temp;
            if node.dot_all {
                array_add(*ranges, .{ low = 0, high = MAXIMUM_UNICODE_CODEPOINT });
            } else {
                array_add(*ranges, .{ low = 0x0000, high = 0x0009 });
                array_add(*ranges, .{ low = 0x000B, high = 0x000C });
                array_add(*ranges, .{ low = 0x000E, high = 0x2027 });
                array_add(*ranges, .{ low = 0x202A, high = MAXIMUM_UNICODE_CODEPOINT });
            }
            return build_utf8_ranges_fragment(builder, ranges);

        case .CAPTURE;
            inner := build_automaton_fragment(builder, node.child);
            if builder.reversed {
                return inner;
            }
            start_capture := add_automaton_state(builder, .SAVE_CAPTURE_START);
            builder.states[start_capture].capture_index = cast(s32) node.capture_index;
            builder.states[start_capture].first_target = inner.start_state;
            end_capture := add_automaton_state(builder, .SAVE_CAPTURE_END);
            builder.states[end_capture].capture_index = cast(s32) node.capture_index;
            patch_fragment(builder, inner.exit_patches, end_capture);
            return make_fragment(start_capture, end_capture);

        case .SEQUENCE;
            if node.children.count == 0 {
                state := add_automaton_state(builder, .EPSILON);
                return make_fragment(state, state);
            }
            if builder.reversed {
                current := build_automaton_fragment(builder, node.children[node.children.count - 1]);
                for < index: 0..node.children.count-2 {
                    next := build_automaton_fragment(builder, node.children[index]);
                    patch_fragment(builder, current.exit_patches, next.start_state);
                    current.exit_patches = next.exit_patches;
                }
                return current;
            }
            current := build_automaton_fragment(builder, node.children[0]);
            for index: 1..node.children.count-1 {
                next := build_automaton_fragment(builder, node.children[index]);
                patch_fragment(builder, current.exit_patches, next.start_state);
                current.exit_patches = next.exit_patches;
            }
            return current;

        case .ALTERNATION;
            return build_alternation_fragment(builder, node.children);

        case .REPETITION;
            return build_repetition_fragment(builder, node);
    }
}

build_alternation_fragment :: (builder: *Byte_Automaton_Builder, children: []*Expression_Node) -> Automaton_Fragment {
    if children.count == 0 {
        state := add_automaton_state(builder, .EPSILON);
        return make_fragment(state, state);
    }
    if children.count == 1 return build_automaton_fragment(builder, children[0]);

    first_fragment := build_automaton_fragment(builder, children[0]);
    for index: 1..children.count-1 {
        next_fragment := build_automaton_fragment(builder, children[index]);
        split_state := add_automaton_state(builder, .SPLIT);
        builder.states[split_state].first_target = first_fragment.start_state;
        builder.states[split_state].second_target = next_fragment.start_state;
        for next_fragment.exit_patches array_add(*first_fragment.exit_patches, it);
        first_fragment.start_state = split_state;
    }
    return first_fragment;
}

build_repetition_fragment :: (builder: *Byte_Automaton_Builder, node: *Expression_Node) -> Automaton_Fragment {
    minimum_repeat := node.minimum_repeat;
    maximum_repeat := node.maximum_repeat;
    greedy := node.greedy;

    if maximum_repeat == 0 {
        state := add_automaton_state(builder, .EPSILON);
        return make_fragment(state, state);
    }

    if maximum_repeat == -1 {
        if minimum_repeat == 0 {
            child_fragment := build_automaton_fragment(builder, node.child);
            split_state := add_automaton_state(builder, .SPLIT);
            if greedy {
                builder.states[split_state].first_target = child_fragment.start_state;
                builder.states[split_state].second_target = -1;
            } else {
                builder.states[split_state].first_target = -1;
                builder.states[split_state].second_target = child_fragment.start_state;
            }
            patch_fragment(builder, child_fragment.exit_patches, split_state);
            return make_fragment(split_state, split_state);
        }

        head := build_automaton_fragment(builder, node.child);
        for 1..minimum_repeat-1 {
            next := build_automaton_fragment(builder, node.child);
            patch_fragment(builder, head.exit_patches, next.start_state);
            head.exit_patches = next.exit_patches;
        }
        split_state := add_automaton_state(builder, .SPLIT);
        if greedy {
            builder.states[split_state].first_target = head.start_state;
            builder.states[split_state].second_target = -1;
        } else {
            builder.states[split_state].first_target = -1;
            builder.states[split_state].second_target = head.start_state;
        }
        if minimum_repeat > 1 {
            loop_body := build_automaton_fragment(builder, node.child);
            patch_fragment(builder, head.exit_patches, split_state);
            builder.states[split_state].first_target = ifx greedy then loop_body.start_state else -1;
            builder.states[split_state].second_target = ifx greedy then -1 else loop_body.start_state;
            patch_fragment(builder, loop_body.exit_patches, split_state);
        } else {
            patch_fragment(builder, head.exit_patches, split_state);
        }
        return make_fragment(head.start_state, split_state);
    }

    has_head := false;
    head: Automaton_Fragment;
    head.exit_patches.allocator = temp;

    for 0..minimum_repeat-1 {
        next := build_automaton_fragment(builder, node.child);
        if !has_head {
            head = next;
            has_head = true;
        } else {
            patch_fragment(builder, head.exit_patches, next.start_state);
            head.exit_patches = next.exit_patches;
        }
    }

    optional_count := maximum_repeat - minimum_repeat;
    for 0..optional_count-1 {
        child_fragment := build_automaton_fragment(builder, node.child);
        split_state := add_automaton_state(builder, .SPLIT);
        if greedy {
            builder.states[split_state].first_target = child_fragment.start_state;
            builder.states[split_state].second_target = -1;
        } else {
            builder.states[split_state].first_target = -1;
            builder.states[split_state].second_target = child_fragment.start_state;
        }
        optional_fragment: Automaton_Fragment;
        optional_fragment.start_state = split_state;
        optional_fragment.exit_patches.allocator = temp;
        array_add(*optional_fragment.exit_patches, split_state);
        for child_fragment.exit_patches array_add(*optional_fragment.exit_patches, it);

        if !has_head {
            head = optional_fragment;
            has_head = true;
        } else {
            patch_fragment(builder, head.exit_patches, optional_fragment.start_state);
            head.exit_patches = optional_fragment.exit_patches;
        }
    }

    if !has_head {
        state := add_automaton_state(builder, .EPSILON);
        return make_fragment(state, state);
    }
    return head;
}

build_utf8_ranges_fragment :: (builder: *Byte_Automaton_Builder, ranges: [] Codepoint_Range) -> Automaton_Fragment {
    if ranges.count == 0 {
        dead_state := add_automaton_state(builder, .BYTE_RANGE);
        builder.states[dead_state].range_low = 1;
        builder.states[dead_state].range_high = 0;
        return make_fragment(dead_state, dead_state);
    }

    sequences: [..] Utf8_Byte_Sequence;
    sequences.allocator = temp;
    for ranges {
        append_utf8_byte_sequences(*sequences, it.low, it.high);
    }

    if sequences.count == 1 {
        return emit_utf8_byte_sequence(builder, sequences[0]);
    }

    first_fragment := emit_utf8_byte_sequence(builder, sequences[0]);
    for index: 1..sequences.count-1 {
        next_fragment := emit_utf8_byte_sequence(builder, sequences[index]);
        split_state := add_automaton_state(builder, .SPLIT);
        builder.states[split_state].first_target = first_fragment.start_state;
        builder.states[split_state].second_target = next_fragment.start_state;
        for next_fragment.exit_patches array_add(*first_fragment.exit_patches, it);
        first_fragment.start_state = split_state;
    }
    return first_fragment;
}

emit_utf8_byte_sequence :: (builder: *Byte_Automaton_Builder, sequence: Utf8_Byte_Sequence) -> Automaton_Fragment {
    first_state: s32 = -1;
    previous_state: s32 = -1;
    if builder.reversed {
        for < index: 0..sequence.length-1 {
            byte_state := add_automaton_state(builder, .BYTE_RANGE);
            builder.states[byte_state].range_low = sequence.lows[index];
            builder.states[byte_state].range_high = sequence.highs[index];
            if first_state == -1 first_state = byte_state;
            if previous_state != -1 builder.states[previous_state].first_target = byte_state;
            previous_state = byte_state;
        }
    } else {
        for index: 0..sequence.length-1 {
            byte_state := add_automaton_state(builder, .BYTE_RANGE);
            builder.states[byte_state].range_low = sequence.lows[index];
            builder.states[byte_state].range_high = sequence.highs[index];
            if first_state == -1 first_state = byte_state;
            if previous_state != -1 builder.states[previous_state].first_target = byte_state;
            previous_state = byte_state;
        }
    }
    return make_fragment(first_state, previous_state);
}

Utf8_Byte_Sequence :: struct {
    lows: [4] u8;
    highs: [4] u8;
    length: int;
}

append_utf8_byte_sequences :: (output: *[..] Utf8_Byte_Sequence, low: u32, high: u32) {
    if low > high return;
    if low <= 0x7F {
        part_high := min(high, cast(u32) 0x7F);
        sequence: Utf8_Byte_Sequence;
        sequence.length = 1;
        sequence.lows[0] = cast(u8) low;
        sequence.highs[0] = cast(u8) part_high;
        array_add(output, sequence);
        if high > 0x7F append_utf8_byte_sequences(output, 0x80, high);
        return;
    }
    if low <= 0x7FF {
        part_high := min(high, cast(u32) 0x7FF);
        append_multibyte_sequences(output, low, part_high, 2);
        if high > 0x7FF append_utf8_byte_sequences(output, 0x800, high);
        return;
    }
    if low <= 0xFFFF {
        part_high := min(high, cast(u32) 0xFFFF);
        append_multibyte_sequences(output, low, part_high, 3);
        if high > 0xFFFF append_utf8_byte_sequences(output, 0x10000, high);
        return;
    }
    append_multibyte_sequences(output, low, min(high, cast(u32) MAXIMUM_UNICODE_CODEPOINT), 4);
}

append_multibyte_sequences :: (output: *[..] Utf8_Byte_Sequence, low: u32, high: u32, byte_length: int) {
    if low > high return;
    low_bytes: [4] u8;
    high_bytes: [4] u8;
    encode_utf8(low, *low_bytes);
    encode_utf8(high, *high_bytes);

    same_prefix := true;
    for index: 0..byte_length-2 {
        if low_bytes[index] != high_bytes[index] {
            same_prefix = false;
            break;
        }
    }

    if same_prefix {
        sequence: Utf8_Byte_Sequence;
        sequence.length = byte_length;
        for index: 0..byte_length-1 {
            sequence.lows[index] = low_bytes[index];
            sequence.highs[index] = high_bytes[index];
        }
        array_add(output, sequence);
        return;
    }

    split_index := 0;
    while split_index < byte_length - 1 && low_bytes[split_index] == high_bytes[split_index] {
        split_index += 1;
    }

    shift := cast(u32) ((byte_length - 1 - split_index) * 6);
    mask := (cast(u32) 1 << shift) - 1;

    if (low & mask) != 0 {
        aligned_low := (low | mask);
        append_multibyte_sequences(output, low, min(aligned_low, high), byte_length);
        if aligned_low >= high return;
        append_multibyte_sequences(output, aligned_low + 1, high, byte_length);
        return;
    }

    if (high & mask) != mask {
        aligned_high := (high & ~mask) - 1;
        append_multibyte_sequences(output, low, aligned_high, byte_length);
        append_multibyte_sequences(output, aligned_high + 1, high, byte_length);
        return;
    }

    sequence: Utf8_Byte_Sequence;
    sequence.length = byte_length;
    for index: 0..byte_length-1 {
        sequence.lows[index] = low_bytes[index];
        sequence.highs[index] = high_bytes[index];
    }
    array_add(output, sequence);
}

compute_byte_equivalence_classes :: (automaton: *Byte_Automaton) {
    boundaries: [257] bool;
    boundaries[0] = true;
    boundaries[256] = true;

    for automaton.states {
        if it.kind == .BYTE_RANGE && it.range_low <= it.range_high {
            boundaries[it.range_low] = true;
            boundaries[cast(int) it.range_high + 1] = true;
        }
    }

    current_class: u8 = 0;
    automaton.class_representatives[0] = 0;
    automaton.byte_classes[0] = 0;

    for byte_index: 1..255 {
        if boundaries[byte_index] {
            current_class += 1;
            automaton.class_representatives[current_class] = cast(u8) byte_index;
        }
        automaton.byte_classes[byte_index] = current_class;
    }

    automaton.class_count = cast(int) current_class + 1;
}

collect_one_pass_epsilon :: (automaton: *Byte_Automaton, state_index: s32, slot_mask: u32, visited: [] int, generation: int, output_states: *[..] s32, output_masks: *[..] u32) -> bool {
    if state_index < 0 return true;
    if visited[state_index] == generation return false;
    visited[state_index] = generation;

    state := automaton.states[state_index];
    if #complete state.kind == {
        case .MATCH; #through;
        case .BYTE_RANGE;
            array_add(output_states, state_index);
            array_add(output_masks, slot_mask);
            return true;

        case .EPSILON;
            return collect_one_pass_epsilon(automaton, state.first_target, slot_mask, visited, generation, output_states, output_masks);

        case .SPLIT;
            if !collect_one_pass_epsilon(automaton, state.first_target, slot_mask, visited, generation, output_states, output_masks) return false;
            return collect_one_pass_epsilon(automaton, state.second_target, slot_mask, visited, generation, output_states, output_masks);

        case .SAVE_CAPTURE_START;
            bit := cast(u32) 1 << cast(u32) (state.capture_index * 2);
            return collect_one_pass_epsilon(automaton, state.first_target, slot_mask | bit, visited, generation, output_states, output_masks);

        case .SAVE_CAPTURE_END;
            bit := cast(u32) 1 << cast(u32) (state.capture_index * 2 + 1);
            return collect_one_pass_epsilon(automaton, state.first_target, slot_mask | bit, visited, generation, output_states, output_masks);
    }
}

apply_one_pass_slot_mask :: inline (slot_mask: u32, position: int, captures: [] RegExp_Span) #no_abc {
    remaining := slot_mask;
    while remaining != 0 {
        bit_offset: u32 = ---;
        #if CPU == .X64 {
            #asm {
                bsf.d bit_offset, remaining;
            }
        } else {
            bit_offset = 0;
            while (remaining & (cast(u32) 1 << bit_offset)) == 0 bit_offset += 1;
        }
        capture_index := cast(int) (bit_offset >> 1);
        if capture_index < captures.count {
            if (bit_offset & 1) == 0 {
                captures.data[capture_index].start = position;
            } else {
                captures.data[capture_index].end = position;
                captures.data[capture_index].matched = true;
            }
        }
        remaining &= remaining - 1;
    }
}

build_start_state :: (cache: *Deterministic_Automaton_Cache) -> u32 {
    states: [..] s32;
    states.allocator = temp;
    cache.current_generation += 1;
    is_match := compute_epsilon_closure(cache, cache.automaton.start_state, *states);
    state_id := register_deterministic_state(cache, states, is_match);
    return state_id;
}

compute_epsilon_closure :: (cache: *Deterministic_Automaton_Cache, start_state: s32, output_states: *[..] s32) -> bool {
    stack: [..] s32;
    stack.allocator = temp;
    array_add(*stack, start_state);
    is_match := false;

    while stack.count > 0 {
        last_index := stack.count - 1;
        state_index := stack[last_index];
        stack.count = last_index;
        if state_index < 0 continue;
        if cache.visited_generation[state_index] == cache.current_generation continue;
        cache.visited_generation[state_index] = cache.current_generation;

        state := cache.automaton.states[state_index];
        if state.kind == {
            case .MATCH;
                is_match = true;
            case .BYTE_RANGE;
                if state.range_low <= state.range_high array_add(output_states, state_index);
            case .EPSILON; #through;
            case .SAVE_CAPTURE_START; #through;
            case .SAVE_CAPTURE_END;
                array_add(*stack, state.first_target);
            case .SPLIT;
                array_add(*stack, state.second_target);
                array_add(*stack, state.first_target);
        }
    }

    return is_match;
}

compute_next_deterministic_state :: (cache: *Deterministic_Automaton_Cache, state_index: u32, class_index: u32, include_start: bool) -> u32, bool {
    offset := cache.state_set_offsets[state_index];
    length := cache.state_set_lengths[state_index];
    representative := cache.automaton.class_representatives[class_index];

    next_states: [..] s32;
    next_states.allocator = temp;
    cache.current_generation += 1;
    is_match := false;

    for index: 0..length-1 {
        automaton_index := cache.state_set_storage[offset + index];
        state := cache.automaton.states[automaton_index];
        if state.kind == .BYTE_RANGE && representative >= state.range_low && representative <= state.range_high {
            if compute_epsilon_closure(cache, state.first_target, *next_states) {
                is_match = true;
            }
        }
    }

    if include_start {
        if compute_epsilon_closure(cache, cache.automaton.start_state, *next_states) {
            is_match = true;
        }
    }

    if next_states.count == 0 && !is_match {
        cache.transitions[(state_index << cache.stride_shift) | class_index] = DEAD_STATE;
        return DEAD_STATE, false;
    }

    quick_sort(next_states, (left: s32, right: s32) -> int {
        if left < right return -1;
        if left > right return 1;
        return 0;
    });

    current_bytes := cache.transitions.count * size_of(u32) + cache.state_set_storage.count * size_of(s32);
    if current_bytes > MAXIMUM_CACHE_BYTES {
        cache.flush_count += 1;
        if cache.flush_count >= MAXIMUM_CACHE_FLUSHES {
            cache.disabled = true;
            return DEAD_STATE, true;
        }
        flush_deterministic_cache(cache);
        return UNKNOWN_STATE, false;
    }

    target_state_id := register_deterministic_state(cache, next_states, is_match);
    cache.transitions[(state_index << cache.stride_shift) | class_index] = target_state_id;
    return target_state_id, false;
}

register_deterministic_state :: (cache: *Deterministic_Automaton_Cache, states: [] s32, is_match: bool) -> u32 {
    hash_value := hash_state_set(states, is_match);
    found, existing := table_find(*cache.state_lookup_table, hash_value);
    if found {
        existing_offset := cache.state_set_offsets[existing];
        existing_length := cache.state_set_lengths[existing];
        if existing_length == states.count {
            same := true;
            for 0..states.count-1 {
                if cache.state_set_storage[existing_offset + it] != states[it] {
                    same = false;
                    break;
                }
            }
            if same {
                return (cast(u32) existing) | (ifx is_match then MATCH_FLAG_BIT else cast(u32) 0);
            }
        }
    }

    state_id := cache.state_count;
    cache.state_count += 1;

    required_transitions := cast(int) cache.state_count * cache.stride;
    if cache.transitions.count < required_transitions {
        new_capacity := max(cast(int) cache.state_count * 2, 64);
        old_count := cache.transitions.count;
        array_resize(*cache.transitions, new_capacity * cache.stride, initialize = false);
        memset(cache.transitions.data + old_count, 0, (cache.transitions.count - old_count) * size_of(u32));
        array_resize(*cache.state_set_offsets, new_capacity, initialize = true);
        array_resize(*cache.state_set_lengths, new_capacity, initialize = true);
    }

    storage_offset := cache.state_set_storage.count;
    for states array_add(*cache.state_set_storage, it);
    cache.state_set_offsets[state_id] = storage_offset;
    cache.state_set_lengths[state_id] = states.count;

    if !found table_set(*cache.state_lookup_table, hash_value, cast(s32) state_id);

    return state_id | (ifx is_match then MATCH_FLAG_BIT else cast(u32) 0);
}

flush_deterministic_cache :: (cache: *Deterministic_Automaton_Cache) {
    memset(cache.transitions.data, 0, cache.transitions.count * size_of(u32));
    cache.state_set_storage.count = 0;
    table_reset(*cache.state_lookup_table);
    cache.state_count = 3;
    cache.start_state_id = build_start_state(cache);
}

hash_state_set :: (states: [] s32, is_match: bool) -> u64 {
    hash_value: u64 = 14695981039346656037;
    if is_match hash_value = (hash_value ^ 1) * 1099511628211;
    for states {
        hash_value = (hash_value ^ cast(u64) it) * 1099511628211;
    }
    return hash_value;
}

next_power_of_two :: (value: int) -> int {
    result := 1;
    while result < value result <<= 1;
    return result;
}
