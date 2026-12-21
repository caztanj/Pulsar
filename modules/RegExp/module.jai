compile :: (pattern: string, flags: RegExp_Flags = .NONE, syntax: RegExp_Syntax = .STANDARD) -> RegExp, RegExp_Error {
    regexp: RegExp;
    init(*regexp.pool);
    pool_allocator := Allocator.{ proc = flat_pool_allocator_proc, data = *regexp.pool };

    root, parsed_capture_count, named_captures, error := parse_expression(pattern, flags, syntax, pool_allocator);
    if error.code != .NONE {
        fini(*regexp.pool);
        return .{}, error;
    }

    regexp.flags = flags;
    regexp.syntax = syntax;
    regexp.capture_count = parsed_capture_count;
    regexp.named_captures = named_captures;

    analysis := analyze_expression(root, parsed_capture_count, flags, pool_allocator);
    regexp.capabilities = analysis.capabilities;
    regexp.minimum_match_length = analysis.minimum_match_length;
    regexp.maximum_match_length = analysis.maximum_match_length;
    regexp.prefilter = analysis.prefilter;

    regexp.forward_bytecode = compile_bytecode_program(root, parsed_capture_count, false, pool_allocator);

    if (regexp.capabilities & .CAN_USE_DETERMINISTIC_AUTOMATON) != 0 {
        regexp.forward_automaton = compile_byte_automaton(root, parsed_capture_count, false, pool_allocator);
        regexp.reverse_automaton = compile_byte_automaton(root, 0, true, pool_allocator);
        if parsed_capture_count > 0 && (regexp.capabilities & .HAS_REPEATED_CAPTURE) == 0 {
            one_pass, one_pass_ok := compile_one_pass_automaton(*regexp.forward_automaton, pool_allocator);
            if one_pass_ok {
                regexp.one_pass_automaton = one_pass;
                regexp.capabilities |= .CAN_USE_ONE_PASS;
            }
        }
    }

    regexp.compiled = true;
    return regexp, .{};
}

deinit :: (regexp: *RegExp) {
    if !regexp.compiled return;
    fini(*regexp.pool);
    regexp.* = .{};
}

init :: (matcher: *RegExp_Matcher, regexp: *RegExp) {
    matcher.* = .{};
    matcher.regexp = regexp;
    if regexp && regexp.compiled && (regexp.capabilities & .CAN_USE_DETERMINISTIC_AUTOMATON) != 0 {
        init_deterministic_cache(*matcher.forward_cache, *regexp.forward_automaton);
        init_deterministic_cache(*matcher.reverse_cache, *regexp.reverse_automaton);
    }
}

deinit :: (matcher: *RegExp_Matcher) {
    deinit_deterministic_cache(*matcher.forward_cache);
    deinit_deterministic_cache(*matcher.reverse_cache);
    array_reset(*matcher.visited_bits);
    array_reset(*matcher.backtrack_frames);
    array_reset(*matcher.capture_undo_log);
    array_reset(*matcher.empty_check_stack);
    array_reset(*matcher.pike_current_threads);
    array_reset(*matcher.pike_next_threads);
    array_reset(*matcher.pike_delayed_threads);
    array_reset(*matcher.pike_seen_generation);
    array_reset(*matcher.pike_capture_pool);
    array_reset(*matcher.scratch_captures);
    matcher.* = .{};
}

set_step_limit :: (matcher: *RegExp_Matcher, step_limit: int) {
    matcher.step_limit = step_limit;
}

is_match :: (regexp: *RegExp, input: string, start_index := 0, anchored := false) -> bool {
    matcher: RegExp_Matcher;
    init(*matcher, regexp);
    defer deinit(*matcher);
    return is_match(*matcher, input, start_index, anchored);
}

is_match :: (matcher: *RegExp_Matcher, input: string, start_index := 0, anchored := false) -> bool {
    regexp := matcher.regexp;
    if !regexp || !regexp.compiled return false;
    if start_index < 0 || start_index > input.count return false;
    if input.count - start_index < regexp.minimum_match_length return false;

    effective_anchored := anchored || (regexp.flags & .STICKY) != 0;

    if regexp.prefilter.kind == .EXACT_LITERAL || regexp.prefilter.kind == .EXACT_LITERAL_SET {
        found, _, _ := prefilter_match_exact(*regexp.prefilter, input, start_index, effective_anchored);
        return found;
    }

    if (regexp.capabilities & .CAN_USE_DETERMINISTIC_AUTOMATON) != 0 && matcher.forward_cache.initialized && !matcher.forward_cache.disabled {
        found, _, failed_cache := run_lazy_deterministic_forward(*matcher.forward_cache, *regexp.prefilter, input, start_index, effective_anchored, true);
        if !failed_cache return found;
    }

    if (regexp.capabilities & .REQUIRES_FULL_BACKTRACKING) != 0 {
        matcher.steps_taken = 0;
        matcher.step_limit_exceeded = false;
        scratch_captures: [] RegExp_Span;
        if (regexp.capabilities & .HAS_BACKREFERENCE) != 0 {
            array_resize(*matcher.scratch_captures, regexp.capture_count + 1, initialize = true);
            scratch_captures = matcher.scratch_captures;
        }
        return execute_full_backtracker(matcher, *regexp.forward_bytecode, *regexp.prefilter, input, start_index, effective_anchored, scratch_captures, false);
    }

    return execute_pike_virtual_machine(matcher, *regexp.forward_bytecode, input, start_index, input.count, effective_anchored, .[]);
}

find :: (regexp: *RegExp, input: string, start_index := 0, anchored := false) -> found: bool, RegExp_Span {
    matcher: RegExp_Matcher;
    init(*matcher, regexp);
    defer deinit(*matcher);
    found, span := find(*matcher, input, start_index, anchored);
    return found, span;
}

find :: (matcher: *RegExp_Matcher, input: string, start_index := 0, anchored := false) -> found: bool, RegExp_Span {
    regexp := matcher.regexp;
    if !regexp || !regexp.compiled return false, .{};
    if start_index < 0 || start_index > input.count return false, .{};
    if input.count - start_index < regexp.minimum_match_length return false, .{};

    effective_anchored := anchored || (regexp.flags & .STICKY) != 0;

    if regexp.prefilter.kind == .EXACT_LITERAL || regexp.prefilter.kind == .EXACT_LITERAL_SET {
        found, match_start, match_end := prefilter_match_exact(*regexp.prefilter, input, start_index, effective_anchored);
        if !found return false, .{};
        return true, .{ start = match_start, end = match_end, matched = true };
    }

    can_use_two_pass_deterministic := (regexp.capabilities & .CAN_USE_DETERMINISTIC_AUTOMATON) != 0 &&
                                      (regexp.capabilities & .HAS_LAZY_QUANTIFIER) == 0 &&
                                      (regexp.capabilities & .HAS_PRIORITY_ALTERNATION) == 0 &&
                                      matcher.forward_cache.initialized && !matcher.forward_cache.disabled &&
                                      matcher.reverse_cache.initialized && !matcher.reverse_cache.disabled;

    if can_use_two_pass_deterministic {
        found, match_end, forward_failed := run_lazy_deterministic_forward(*matcher.forward_cache, *regexp.prefilter, input, start_index, effective_anchored, false);
        if !forward_failed {
            if !found return false, .{};
            match_start, reverse_failed := run_lazy_deterministic_reverse(*matcher.reverse_cache, input, match_end, start_index);
            if !reverse_failed {
                return true, .{ start = match_start, end = match_end, matched = true };
            }
        }
    }

    single_capture: [1] RegExp_Span;
    if match_dispatch(matcher, input, single_capture, start_index, effective_anchored) {
        return true, single_capture[0];
    }
    return false, .{};
}

match :: (regexp: *RegExp, input: string, captures: [] RegExp_Span, start_index := 0, anchored := false) -> bool {
    matcher: RegExp_Matcher;
    init(*matcher, regexp);
    defer deinit(*matcher);
    return match(*matcher, input, captures, start_index, anchored);
}

match :: (matcher: *RegExp_Matcher, input: string, captures: [] RegExp_Span, start_index := 0, anchored := false) -> bool {
    regexp := matcher.regexp;
    if !regexp || !regexp.compiled return false;
    if start_index < 0 || start_index > input.count return false;
    if input.count - start_index < regexp.minimum_match_length return false;

    effective_anchored := anchored || (regexp.flags & .STICKY) != 0;
    return match_dispatch(matcher, input, captures, start_index, effective_anchored);
}

find_all :: (regexp: *RegExp, input: string, allocator := context.allocator) -> [..] RegExp_Span {
    matcher: RegExp_Matcher;
    init(*matcher, regexp);
    defer deinit(*matcher);
    return find_all(*matcher, input, allocator);
}

find_all :: (matcher: *RegExp_Matcher, input: string, allocator := context.allocator) -> [..] RegExp_Span {
    results: [..] RegExp_Span;
    results.allocator = allocator;

    cursor := 0;
    while cursor <= input.count {
        found, span := find(matcher, input, cursor, false);
        if !found break;
        array_add(*results, span);
        if span.end == span.start {
            if span.end >= input.count break;
            cursor = span.end + 1;
        } else {
            cursor = span.end;
        }
    }

    return results;
}

capture_count :: (regexp: *RegExp) -> int {
    return regexp.capture_count;
}

find_named_capture :: (regexp: *RegExp, name: string) -> found: bool, int {
    for regexp.named_captures {
        if it.name == name return true, it.capture_index;
    }
    return false, -1;
}

RegExp_Syntax :: enum {
    STANDARD;
    ECMASCRIPT;
}

RegExp_Flags :: enum_flags u16 {
    IGNORE_CASE;
    MULTILINE;
    DOT_ALL;
    UNICODE;
    UNICODE_SETS;
    STICKY;
    GLOBAL;
    HAS_INDICES;
    NONE :: 0;
}

RegExp_Error_Code :: enum {
    NONE;
    INVALID_SYNTAX;
    INVALID_FLAGS;
    INVALID_QUANTIFIER;
    INVALID_GROUP;
    INVALID_ESCAPE;
    INVALID_CHARACTER_CLASS;
    INVALID_BACKREFERENCE;
    UNCLOSED_GROUP;
    UNCLOSED_CHARACTER_CLASS;
    UNMATCHED_CLOSING_PARENTHESIS;
}

RegExp_Error :: struct {
    code: RegExp_Error_Code;
    message: string;
    offset: int;
}

RegExp_Span :: struct {
    start: int;
    end: int;
    matched: bool;
}

Named_Capture :: struct {
    name: string;
    capture_index: int;
}

RegExp :: struct {
    compiled: bool;
    flags: RegExp_Flags;
    syntax: RegExp_Syntax;
    capabilities: RegExp_Capabilities;
    capture_count: int;
    named_captures: [] Named_Capture;
    minimum_match_length: int;
    maximum_match_length: int;
    prefilter: RegExp_Prefilter;
    forward_bytecode: Bytecode_Program;
    forward_automaton: Byte_Automaton;
    reverse_automaton: Byte_Automaton;
    one_pass_automaton: One_Pass_Automaton;
    pool: Flat_Pool;
}

RegExp_Matcher :: struct {
    regexp: *RegExp;
    forward_cache: Deterministic_Automaton_Cache;
    reverse_cache: Deterministic_Automaton_Cache;
    visited_bits: [..] u64;
    backtrack_frames: [..] Backtrack_Frame;
    capture_undo_log: [..] Capture_Undo_Entry;
    empty_check_stack: [..] Empty_Check_Entry;
    pike_current_threads: [..] Pike_Thread;
    pike_next_threads: [..] Pike_Thread;
    pike_delayed_threads: [..] Pike_Delayed_Thread;
    pike_seen_generation: [..] int;
    pike_capture_pool: [..] RegExp_Span;
    scratch_captures: [..] RegExp_Span;
    pike_generation: int;
    step_limit: int;
    steps_taken: int;
    step_limit_exceeded: bool;
}

#scope_file

match_dispatch :: (matcher: *RegExp_Matcher, input: string, captures: [] RegExp_Span, start_index: int, anchored: bool) -> bool #no_abc {
    regexp := matcher.regexp;

    if (regexp.prefilter.kind == .EXACT_LITERAL || regexp.prefilter.kind == .EXACT_LITERAL_SET) && captures.count <= 1 {
        found, match_start, match_end := prefilter_match_exact(*regexp.prefilter, input, start_index, anchored);
        if !found return false;
        if captures.count == 1 {
            captures[0] = .{ start = match_start, end = match_end, matched = true };
        }
        return true;
    }

    can_use_two_pass_deterministic := (regexp.capabilities & .CAN_USE_DETERMINISTIC_AUTOMATON) != 0 &&
                                      (regexp.capabilities & .HAS_LAZY_QUANTIFIER) == 0 &&
                                      (regexp.capabilities & .HAS_PRIORITY_ALTERNATION) == 0 &&
                                      matcher.forward_cache.initialized && !matcher.forward_cache.disabled &&
                                      matcher.reverse_cache.initialized && !matcher.reverse_cache.disabled;

    if can_use_two_pass_deterministic {
        found, match_end, forward_failed := run_lazy_deterministic_forward(*matcher.forward_cache, *regexp.prefilter, input, start_index, anchored, false);
        if !forward_failed {
            if !found return false;
            match_start, reverse_failed := run_lazy_deterministic_reverse(*matcher.reverse_cache, input, match_end, start_index);
            if !reverse_failed {
                if captures.count <= 1 {
                    if captures.count == 1 {
                        captures[0] = .{ start = match_start, end = match_end, matched = true };
                    }
                    return true;
                }
                if (regexp.capabilities & .CAN_USE_ONE_PASS) != 0 && regexp.one_pass_automaton.enabled {
                    if run_one_pass_captures(*regexp.one_pass_automaton, input, match_start, match_end, captures) {
                        return true;
                    }
                }
                narrow_length := match_end - match_start;
                if (narrow_length + 1) * regexp.forward_bytecode.instructions.count <= MAXIMUM_BOUNDED_BACKTRACKER_BITS {
                    return execute_bounded_backtracker(matcher, *regexp.forward_bytecode, input, match_start, match_end, true, captures);
                }
                return execute_pike_virtual_machine(matcher, *regexp.forward_bytecode, input, match_start, match_end, true, captures);
            }
        }
    }

    if (regexp.capabilities & .REQUIRES_FULL_BACKTRACKING) != 0 {
        matcher.steps_taken = 0;
        matcher.step_limit_exceeded = false;
        effective_captures := captures;
        if (regexp.capabilities & .HAS_BACKREFERENCE) != 0 && captures.count < regexp.capture_count + 1 {
            array_resize(*matcher.scratch_captures, regexp.capture_count + 1, initialize = true);
            effective_captures = matcher.scratch_captures;
        }
        matched := execute_full_backtracker(matcher, *regexp.forward_bytecode, *regexp.prefilter, input, start_index, anchored, effective_captures, false);
        if matched && effective_captures.data != captures.data {
            copy_count := min(captures.count, effective_captures.count);
            for 0..copy_count-1 captures[it] = effective_captures[it];
        }
        return matched;
    }

    slice_length := input.count - start_index;
    if (slice_length + 1) * regexp.forward_bytecode.instructions.count <= MAXIMUM_BOUNDED_BACKTRACKER_BITS {
        return execute_bounded_backtracker(matcher, *regexp.forward_bytecode, input, start_index, input.count, anchored, captures);
    }

    return execute_pike_virtual_machine(matcher, *regexp.forward_bytecode, input, start_index, input.count, anchored, captures);
}

MAXIMUM_BOUNDED_BACKTRACKER_BITS :: 262144;

#load "unicode.jai";
#load "parser.jai";
#load "prefilter.jai";
#load "bytecode.jai";
#load "automaton.jai";

#import "Basic";
#import "Flat_Pool";
#import "Hash_Table";
#import "Sort";
#import "String";
