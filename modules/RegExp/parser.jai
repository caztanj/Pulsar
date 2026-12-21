#scope_module

parse_expression :: (pattern: string, flags: RegExp_Flags, syntax: RegExp_Syntax, pool_allocator: Allocator) -> root: *Expression_Node, capture_count: int, named_captures: [] Named_Capture, error: RegExp_Error {
    parser: Parser_State;
    parser.pattern = pattern;
    parser.index = 0;
    parser.flags = flags;
    parser.syntax = syntax;
    parser.allocator = pool_allocator;
    parser.capture_count = 0;
    parser.named_captures.allocator = pool_allocator;
    parser.pending_backreferences.allocator = temp;
    parser.scopes.allocator = temp;

    root_scope: Named_Capture_Scope;
    root_scope.current_branch_names.allocator = temp;
    root_scope.all_branch_names.allocator = temp;
    array_add(*parser.scopes, root_scope);

    total_captures := count_capturing_groups(pattern);
    parser.total_capture_count = total_captures;

    root := parse_disjunction(*parser, flags);
    if parser.error.code != .NONE {
        return null, 0, .[], parser.error;
    }

    if parser.index != parser.pattern.count {
        if parser.pattern[parser.index] == #char ")" {
            return null, 0, .[], make_error(.UNMATCHED_CLOSING_PARENTHESIS, "Unmatched closing parenthesis", parser.index);
        }
        return null, 0, .[], make_error(.INVALID_SYNTAX, "Unexpected trailing syntax", parser.index);
    }

    for reference: parser.pending_backreferences {
        found := false;
        matched_index := 0;
        for named: parser.named_captures {
            if named.name == reference.name {
                found = true;
                matched_index = named.capture_index;
                break;
            }
        }
        if !found {
            return null, 0, .[], make_error(.INVALID_BACKREFERENCE, "Unknown named backreference", reference.offset);
        }
        reference.node.backreference_index = matched_index;
        reference.node.ignore_case = reference.ignore_case;
    }

    normalized := normalize_expression(root, pool_allocator);
    return normalized, parser.capture_count, parser.named_captures, .{};
}

analyze_expression :: (root: *Expression_Node, capture_count: int, flags: RegExp_Flags, pool_allocator: Allocator) -> Expression_Analysis {
    analysis: Expression_Analysis;
    analysis.minimum_match_length = 0;
    analysis.maximum_match_length = 0;

    compute_capabilities_and_lengths(root, *analysis, false);

    if (flags & .STICKY) != 0 {
        analysis.capabilities |= .HAS_START_ANCHOR;
    }

    has_disqualifying_deterministic := (analysis.capabilities & (.HAS_BACKREFERENCE | .HAS_LOOKAROUND | .HAS_WORD_BOUNDARY | .HAS_MULTILINE_ANCHOR | .HAS_START_ANCHOR | .HAS_END_ANCHOR)) != 0;
    if !has_disqualifying_deterministic {
        analysis.capabilities |= .CAN_USE_DETERMINISTIC_AUTOMATON;
    }

    requires_backtracking := (analysis.capabilities & (.HAS_BACKREFERENCE | .HAS_LOOKAROUND | .HAS_NULLABLE_REPEAT_CAPTURE)) != 0;
    if requires_backtracking {
        analysis.capabilities |= .REQUIRES_FULL_BACKTRACKING;
    }

    if capture_count > 0 {
        analysis.capabilities |= .HAS_CAPTURES;
    }

    analysis.prefilter = extract_prefilter(root, analysis.capabilities, pool_allocator);
    return analysis;
}

expression_can_match_empty :: (node: *Expression_Node) -> bool {
    if !node return true;
    if #complete node.kind == {
        case .EMPTY;          return true;
        case .LITERAL;        return node.literal.count == 0;
        case .CHARACTER_CLASS; return false;
        case .ANY_CHARACTER;  return false;
        case .ASSERTION;      return true;
        case .SEQUENCE;
            for node.children {
                if !expression_can_match_empty(it) return false;
            }
            return true;
        case .ALTERNATION;
            for node.children {
                if expression_can_match_empty(it) return true;
            }
            return false;
        case .REPETITION;
            if node.minimum_repeat == 0 return true;
            return expression_can_match_empty(node.child);
        case .CAPTURE;
            return expression_can_match_empty(node.child);
        case .BACKREFERENCE;
            return true;
        case .LOOKAROUND;
            return true;
    }
}

expression_contains_capture :: (node: *Expression_Node) -> bool {
    if !node return false;
    if node.kind == .CAPTURE return true;
    if node.child && expression_contains_capture(node.child) return true;
    for node.children {
        if expression_contains_capture(it) return true;
    }
    return false;
}

Expression_Node_Kind :: enum u8 {
    EMPTY;
    LITERAL;
    CHARACTER_CLASS;
    ANY_CHARACTER;
    ASSERTION;
    SEQUENCE;
    ALTERNATION;
    REPETITION;
    CAPTURE;
    BACKREFERENCE;
    LOOKAROUND;
}

Assertion_Kind :: enum u8 {
    START_OF_INPUT;
    END_OF_INPUT;
    START_OF_LINE;
    END_OF_LINE;
    WORD_BOUNDARY;
    NON_WORD_BOUNDARY;
}

Lookaround_Kind :: enum u8 {
    POSITIVE_LOOKAHEAD;
    NEGATIVE_LOOKAHEAD;
    POSITIVE_LOOKBEHIND;
    NEGATIVE_LOOKBEHIND;
}

Expression_Node :: struct {
    kind: Expression_Node_Kind;
    literal: string;
    ranges: [] Codepoint_Range;
    assertion_kind: Assertion_Kind;
    lookaround_kind: Lookaround_Kind;
    children: []*Expression_Node;
    child: *Expression_Node;
    minimum_repeat: int;
    maximum_repeat: int = -1;
    greedy: bool = true;
    capture_index: int;
    inner_capture_start: int;
    inner_capture_end: int;
    backreference_index: int;
    ignore_case: bool;
    dot_all: bool;
    unicode_mode: bool;
    is_ascii_only: bool;
}

RegExp_Capabilities :: enum_flags u32 {
    HAS_BACKREFERENCE;
    HAS_LOOKAROUND;
    HAS_CAPTURES;
    HAS_LAZY_QUANTIFIER;
    HAS_PRIORITY_ALTERNATION;
    HAS_WORD_BOUNDARY;
    HAS_MULTILINE_ANCHOR;
    HAS_START_ANCHOR;
    HAS_END_ANCHOR;
    HAS_NULLABLE_REPEAT_CAPTURE;
    HAS_REPEATED_CAPTURE;
    HAS_NON_ASCII;
    CAN_USE_DETERMINISTIC_AUTOMATON;
    CAN_USE_ONE_PASS;
    REQUIRES_FULL_BACKTRACKING;
    NONE :: 0;
}

Expression_Analysis :: struct {
    capabilities: RegExp_Capabilities;
    minimum_match_length: int;
    maximum_match_length: int;
    prefilter: RegExp_Prefilter;
}

#scope_file

make_error :: (code: RegExp_Error_Code, message: string, offset: int) -> RegExp_Error {
    return .{ code = code, message = message, offset = offset };
}

allocate_node :: (allocator: Allocator, kind: Expression_Node_Kind) -> *Expression_Node {
    node := New(Expression_Node,, allocator);
    node.kind = kind;
    return node;
}

copy_string_in_allocator :: (source: string, allocator: Allocator) -> string {
    if source.count == 0 return "";
    destination := cast(*u8) alloc(source.count,, allocator);
    memcpy(destination, source.data, source.count);
    return string.{ data = destination, count = source.count };
}

count_capturing_groups :: (pattern: string) -> int {
    count := 0;
    in_class := false;
    index := 0;
    while index < pattern.count {
        character := pattern[index];
        if character == #char "\\" {
            index += 2;
            continue;
        }
        if character == #char "[" && !in_class {
            in_class = true;
            index += 1;
            continue;
        }
        if character == #char "]" && in_class {
            in_class = false;
            index += 1;
            continue;
        }
        if in_class {
            index += 1;
            continue;
        }
        if character == #char "(" {
            if index + 1 < pattern.count && pattern[index + 1] == #char "?" {
                if index + 3 < pattern.count && pattern[index + 2] == #char "<" && pattern[index + 3] != #char "=" && pattern[index + 3] != #char "!" {
                    count += 1;
                }
            } else {
                count += 1;
            }
        }
        index += 1;
    }
    return count;
}

parse_disjunction :: (parser: *Parser_State, active_flags: RegExp_Flags) -> *Expression_Node {
    alternatives: [..] *Expression_Node;
    alternatives.allocator = temp;

    first := parse_alternative(parser, active_flags);
    if parser.error.code != .NONE return null;
    array_add(*alternatives, first);

    while parser.index < parser.pattern.count && parser.pattern[parser.index] == #char "|" {
        parser.index += 1;
        merge_scope_branch(parser);
        next := parse_alternative(parser, active_flags);
        if parser.error.code != .NONE return null;
        array_add(*alternatives, next);
    }

    if alternatives.count == 1 return alternatives[0];

    node := allocate_node(parser.allocator, .ALTERNATION);
    node.children = NewArray(alternatives.count, *Expression_Node,, parser.allocator);
    for alternatives node.children[it_index] = it;
    return node;
}

parse_alternative :: (parser: *Parser_State, active_flags: RegExp_Flags) -> *Expression_Node {
    elements: [..] *Expression_Node;
    elements.allocator = temp;

    while parser.index < parser.pattern.count {
        character := parser.pattern[parser.index];
        if character == #char "|" || character == #char ")" break;

        element := parse_term(parser, active_flags);
        if parser.error.code != .NONE return null;
        array_add(*elements, element);
    }

    if elements.count == 0 return allocate_node(parser.allocator, .EMPTY);
    if elements.count == 1 return elements[0];

    node := allocate_node(parser.allocator, .SEQUENCE);
    node.children = NewArray(elements.count, *Expression_Node,, parser.allocator);
    for elements node.children[it_index] = it;
    return node;
}

parse_term :: (parser: *Parser_State, active_flags: RegExp_Flags) -> *Expression_Node {
    start_offset := parser.index;
    character := parser.pattern[parser.index];

    if character == #char "*" || character == #char "+" || character == #char "?" {
        parser.error = make_error(.INVALID_QUANTIFIER, "Nothing to repeat", start_offset);
        return null;
    }

    if character == #char "{" {
        is_quantifier, _, _, _, _ := parse_braced_quantifier(parser.pattern, parser.index);
        if is_quantifier {
            parser.error = make_error(.INVALID_QUANTIFIER, "Nothing to repeat", start_offset);
            return null;
        }
    }

    if character == #char "^" {
        parser.index += 1;
        node := allocate_node(parser.allocator, .ASSERTION);
        node.assertion_kind = ifx (active_flags & .MULTILINE) != 0 then .START_OF_LINE else .START_OF_INPUT;
        return node;
    }

    if character == #char "$" {
        parser.index += 1;
        node := allocate_node(parser.allocator, .ASSERTION);
        node.assertion_kind = ifx (active_flags & .MULTILINE) != 0 then .END_OF_LINE else .END_OF_INPUT;
        return node;
    }

    if character == #char "\\" && parser.index + 1 < parser.pattern.count {
        next_character := parser.pattern[parser.index + 1];
        if next_character == #char "b" {
            parser.index += 2;
            node := allocate_node(parser.allocator, .ASSERTION);
            node.assertion_kind = .WORD_BOUNDARY;
            return node;
        }
        if next_character == #char "B" {
            parser.index += 2;
            node := allocate_node(parser.allocator, .ASSERTION);
            node.assertion_kind = .NON_WORD_BOUNDARY;
            return node;
        }
    }

    atom := parse_atom(parser, active_flags);
    if parser.error.code != .NONE return null;

    has_quantifier, minimum_repeat, maximum_repeat, greedy := parse_optional_quantifier(parser);
    if parser.error.code != .NONE return null;

    if !has_quantifier return atom;

    if atom.kind == .LOOKAROUND && parser.syntax == .ECMASCRIPT && (active_flags & (.UNICODE | .UNICODE_SETS)) != 0 {
        parser.error = make_error(.INVALID_QUANTIFIER, "Lookaround assertion cannot be quantified in unicode mode", parser.index);
        return null;
    }

    if atom.kind == .ASSERTION {
        parser.error = make_error(.INVALID_QUANTIFIER, "Assertion cannot be quantified", parser.index);
        return null;
    }

    node := allocate_node(parser.allocator, .REPETITION);
    node.child = atom;
    node.minimum_repeat = minimum_repeat;
    node.maximum_repeat = maximum_repeat;
    node.greedy = greedy;
    return node;
}

parse_atom :: (parser: *Parser_State, active_flags: RegExp_Flags) -> *Expression_Node {
    character := parser.pattern[parser.index];

    if character == #char "." {
        parser.index += 1;
        node := allocate_node(parser.allocator, .ANY_CHARACTER);
        node.dot_all = (active_flags & .DOT_ALL) != 0;
        return node;
    }

    if character == #char "[" {
        return parse_character_class(parser, active_flags);
    }

    if character == #char "(" {
        return parse_group(parser, active_flags);
    }

    if character == #char "\\" {
        return parse_atom_escape(parser, active_flags);
    }

    if (active_flags & (.UNICODE | .UNICODE_SETS)) != 0 && character == #char "]" {
        parser.error = make_error(.INVALID_SYNTAX, "Unmatched closing bracket", parser.index);
        return null;
    }

    if (active_flags & (.UNICODE | .UNICODE_SETS)) != 0 && character == #char "{" {
        parser.error = make_error(.INVALID_SYNTAX, "Lone quantifier bracket", parser.index);
        return null;
    }

    codepoint, byte_length := decode_utf8_forward(parser.pattern, parser.index);
    parser.index += byte_length;
    return make_codepoint_atom(parser, codepoint, active_flags);
}

parse_group :: (parser: *Parser_State, active_flags: RegExp_Flags) -> *Expression_Node {
    start_offset := parser.index;
    parser.index += 1;

    if parser.index < parser.pattern.count && parser.pattern[parser.index] == #char "?" {
        parser.index += 1;
        if parser.index >= parser.pattern.count {
            parser.error = make_error(.INVALID_GROUP, "Incomplete group syntax", start_offset);
            return null;
        }

        marker := parser.pattern[parser.index];
        if marker == #char ":" {
            parser.index += 1;
            push_named_capture_scope(parser);
            child := parse_disjunction(parser, active_flags);
            if parser.error.code != .NONE return null;
            if !consume_closing_parenthesis(parser, start_offset) return null;
            pop_named_capture_scope(parser);
            return child;
        }

        if marker == #char "=" || marker == #char "!" {
            parser.index += 1;
            push_named_capture_scope(parser);
            child := parse_disjunction(parser, active_flags);
            if parser.error.code != .NONE return null;
            if !consume_closing_parenthesis(parser, start_offset) return null;
            pop_named_capture_scope(parser);
            node := allocate_node(parser.allocator, .LOOKAROUND);
            node.lookaround_kind = ifx marker == #char "=" then .POSITIVE_LOOKAHEAD else .NEGATIVE_LOOKAHEAD;
            node.child = child;
            return node;
        }

        if marker == #char "<" {
            parser.index += 1;
            if parser.index >= parser.pattern.count {
                parser.error = make_error(.INVALID_GROUP, "Incomplete group syntax", start_offset);
                return null;
            }
            next_marker := parser.pattern[parser.index];
            if next_marker == #char "=" || next_marker == #char "!" {
                parser.index += 1;
                push_named_capture_scope(parser);
                child := parse_disjunction(parser, active_flags);
                if parser.error.code != .NONE return null;
                if !consume_closing_parenthesis(parser, start_offset) return null;
                pop_named_capture_scope(parser);
                node := allocate_node(parser.allocator, .LOOKAROUND);
                node.lookaround_kind = ifx next_marker == #char "=" then .POSITIVE_LOOKBEHIND else .NEGATIVE_LOOKBEHIND;
                node.child = child;
                return node;
            }

            name_start := parser.index;
            while parser.index < parser.pattern.count && parser.pattern[parser.index] != #char ">" {
                parser.index += 1;
            }
            if parser.index >= parser.pattern.count {
                parser.error = make_error(.INVALID_GROUP, "Unclosed named capture group name", start_offset);
                return null;
            }
            name := slice(parser.pattern, name_start, parser.index - name_start);
            parser.index += 1;
            if name.count == 0 {
                parser.error = make_error(.INVALID_GROUP, "Empty capture group name", name_start);
                return null;
            }
            if !register_named_capture(parser, name, name_start) return null;

            parser.capture_count += 1;
            capture_index := parser.capture_count;
            named_entry: Named_Capture;
            named_entry.name = copy_string_in_allocator(name, parser.allocator);
            named_entry.capture_index = capture_index;
            array_add(*parser.named_captures, named_entry);

            inner_start := parser.capture_count + 1;
            push_named_capture_scope(parser);
            child := parse_disjunction(parser, active_flags);
            if parser.error.code != .NONE return null;
            if !consume_closing_parenthesis(parser, start_offset) return null;
            pop_named_capture_scope(parser);
            inner_end := parser.capture_count;

            node := allocate_node(parser.allocator, .CAPTURE);
            node.capture_index = capture_index;
            node.inner_capture_start = inner_start;
            node.inner_capture_end = inner_end;
            node.child = child;
            return node;
        }

        updated_flags, success := parse_modifier_flags(parser, active_flags, start_offset);
        if !success return null;
        push_named_capture_scope(parser);
        child := parse_disjunction(parser, updated_flags);
        if parser.error.code != .NONE return null;
        if !consume_closing_parenthesis(parser, start_offset) return null;
        pop_named_capture_scope(parser);
        return child;
    }

    parser.capture_count += 1;
    capture_index := parser.capture_count;
    inner_start := parser.capture_count + 1;
    push_named_capture_scope(parser);
    child := parse_disjunction(parser, active_flags);
    if parser.error.code != .NONE return null;
    if !consume_closing_parenthesis(parser, start_offset) return null;
    pop_named_capture_scope(parser);
    inner_end := parser.capture_count;

    node := allocate_node(parser.allocator, .CAPTURE);
    node.capture_index = capture_index;
    node.inner_capture_start = inner_start;
    node.inner_capture_end = inner_end;
    node.child = child;
    return node;
}

parse_modifier_flags :: (parser: *Parser_State, active_flags: RegExp_Flags, group_offset: int) -> RegExp_Flags, bool {
    add_start := parser.index;
    while parser.index < parser.pattern.count {
        character := parser.pattern[parser.index];
        if character == #char "-" || character == #char ":" || character == #char ")" break;
        parser.index += 1;
    }
    add_flags := slice(parser.pattern, add_start, parser.index - add_start);

    has_remove := false;
    remove_flags := "";
    if parser.index < parser.pattern.count && parser.pattern[parser.index] == #char "-" {
        has_remove = true;
        parser.index += 1;
        remove_start := parser.index;
        while parser.index < parser.pattern.count {
            character := parser.pattern[parser.index];
            if character == #char ":" || character == #char ")" break;
            parser.index += 1;
        }
        remove_flags = slice(parser.pattern, remove_start, parser.index - remove_start);
    }

    if parser.index >= parser.pattern.count || parser.pattern[parser.index] != #char ":" {
        parser.error = make_error(.INVALID_GROUP, "Invalid modifier group syntax", group_offset);
        return .NONE, false;
    }
    parser.index += 1;

    if has_remove && add_flags.count == 0 && remove_flags.count == 0 {
        parser.error = make_error(.INVALID_GROUP, "Empty modifier group", group_offset);
        return .NONE, false;
    }

    updated := active_flags;
    for first_index: 0..add_flags.count-1 {
        flag_character := add_flags[first_index];
        if flag_character != #char "i" && flag_character != #char "m" && flag_character != #char "s" {
            parser.error = make_error(.INVALID_FLAGS, "Invalid modifier flag", group_offset);
            return .NONE, false;
        }
        for second_index: first_index+1..add_flags.count-1 {
            if add_flags[second_index] == flag_character {
                parser.error = make_error(.INVALID_FLAGS, "Duplicate modifier flag", group_offset);
                return .NONE, false;
            }
        }
        if flag_character == #char "i" updated |= .IGNORE_CASE;
        if flag_character == #char "m" updated |= .MULTILINE;
        if flag_character == #char "s" updated |= .DOT_ALL;
    }

    for first_index: 0..remove_flags.count-1 {
        flag_character := remove_flags[first_index];
        if flag_character != #char "i" && flag_character != #char "m" && flag_character != #char "s" {
            parser.error = make_error(.INVALID_FLAGS, "Invalid modifier flag", group_offset);
            return .NONE, false;
        }
        for second_index: first_index+1..remove_flags.count-1 {
            if remove_flags[second_index] == flag_character {
                parser.error = make_error(.INVALID_FLAGS, "Duplicate modifier flag", group_offset);
                return .NONE, false;
            }
        }
        for add_index: 0..add_flags.count-1 {
            if add_flags[add_index] == flag_character {
                parser.error = make_error(.INVALID_FLAGS, "Conflicting modifier flag", group_offset);
                return .NONE, false;
            }
        }
        if flag_character == #char "i" updated &= ~.IGNORE_CASE;
        if flag_character == #char "m" updated &= ~.MULTILINE;
        if flag_character == #char "s" updated &= ~.DOT_ALL;
    }

    return updated, true;
}

consume_closing_parenthesis :: (parser: *Parser_State, start_offset: int) -> bool {
    if parser.index >= parser.pattern.count || parser.pattern[parser.index] != #char ")" {
        parser.error = make_error(.UNCLOSED_GROUP, "Unclosed group parenthesis", start_offset);
        return false;
    }
    parser.index += 1;
    return true;
}

push_named_capture_scope :: (parser: *Parser_State) {
    scope: Named_Capture_Scope;
    scope.current_branch_names.allocator = temp;
    scope.all_branch_names.allocator = temp;
    array_add(*parser.scopes, scope);
}

merge_scope_branch :: (parser: *Parser_State) {
    if parser.scopes.count == 0 return;
    current_scope := *parser.scopes[parser.scopes.count - 1];
    for name: current_scope.current_branch_names {
        exists := false;
        for current_scope.all_branch_names {
            if it == name {
                exists = true;
                break;
            }
        }
        if !exists array_add(*current_scope.all_branch_names, name);
    }
    current_scope.current_branch_names.count = 0;
}

pop_named_capture_scope :: (parser: *Parser_State) {
    if parser.scopes.count <= 1 return;
    merge_scope_branch(parser);
    top_scope := parser.scopes[parser.scopes.count - 1];
    parser.scopes.count -= 1;
    parent_scope := *parser.scopes[parser.scopes.count - 1];
    for name: top_scope.all_branch_names {
        exists := false;
        for parent_scope.current_branch_names {
            if it == name {
                exists = true;
                break;
            }
        }
        if !exists array_add(*parent_scope.current_branch_names, name);
    }
}

register_named_capture :: (parser: *Parser_State, name: string, offset: int) -> bool {
    for scope_index: 0..parser.scopes.count-1 {
        for parser.scopes[scope_index].current_branch_names {
            if it == name {
                parser.error = make_error(.INVALID_GROUP, "Duplicate named capture group in same alternative", offset);
                return false;
            }
        }
    }
    current_scope := *parser.scopes[parser.scopes.count - 1];
    array_add(*current_scope.current_branch_names, name);
    return true;
}

parse_atom_escape :: (parser: *Parser_State, active_flags: RegExp_Flags) -> *Expression_Node {
    escape_offset := parser.index;
    parser.index += 1;
    if parser.index >= parser.pattern.count {
        parser.error = make_error(.INVALID_ESCAPE, "Trailing backslash", escape_offset);
        return null;
    }

    unicode_mode := (active_flags & (.UNICODE | .UNICODE_SETS)) != 0;
    ignore_case := (active_flags & .IGNORE_CASE) != 0;
    character := parser.pattern[parser.index];

    if character == #char "d" || character == #char "D" ||
       character == #char "w" || character == #char "W" ||
       character == #char "s" || character == #char "S" {
        parser.index += 1;
        return make_shorthand_class_node(parser, character);
    }

    if character == #char "p" || character == #char "P" {
        ranges: [..] Codepoint_Range;
        ranges.allocator = temp;
        success := parse_unicode_property_escape(parser, *ranges, character == #char "P", unicode_mode);
        if !success return null;
        return make_character_class_node(parser, ranges, false, unicode_mode);
    }

    if character == #char "k" {
        if parser.index + 1 < parser.pattern.count && parser.pattern[parser.index + 1] == #char "<" {
            parser.index += 2;
            name_start := parser.index;
            while parser.index < parser.pattern.count && parser.pattern[parser.index] != #char ">" {
                parser.index += 1;
            }
            if parser.index >= parser.pattern.count {
                parser.error = make_error(.INVALID_BACKREFERENCE, "Unclosed named backreference", escape_offset);
                return null;
            }
            name := slice(parser.pattern, name_start, parser.index - name_start);
            parser.index += 1;
            if name.count == 0 {
                parser.error = make_error(.INVALID_BACKREFERENCE, "Empty named backreference", escape_offset);
                return null;
            }
            node := allocate_node(parser.allocator, .BACKREFERENCE);
            node.ignore_case = ignore_case;
            pending: Pending_Backreference;
            pending.node = node;
            pending.name = name;
            pending.offset = escape_offset;
            pending.ignore_case = ignore_case;
            array_add(*parser.pending_backreferences, pending);
            return node;
        }
        if unicode_mode || parser.total_capture_count > 0 {
            parser.error = make_error(.INVALID_ESCAPE, "Invalid \\k escape", escape_offset);
            return null;
        }
    }

    if character >= #char "1" && character <= #char "9" {
        number := 0;
        number_start := parser.index;
        while parser.index < parser.pattern.count && parser.pattern[parser.index] >= #char "0" && parser.pattern[parser.index] <= #char "9" {
            digit := cast(int) (parser.pattern[parser.index] - #char "0");
            if number < 100000 number = number * 10 + digit;
            parser.index += 1;
        }
        if number <= parser.total_capture_count {
            node := allocate_node(parser.allocator, .BACKREFERENCE);
            node.backreference_index = number;
            node.ignore_case = ignore_case;
            return node;
        }
        if unicode_mode {
            parser.error = make_error(.INVALID_BACKREFERENCE, "Invalid decimal backreference", escape_offset);
            return null;
        }
        parser.index = number_start;
        octal_value := parse_legacy_octal_escape(parser);
        return make_codepoint_atom(parser, octal_value, active_flags);
    }

    if character == #char "0" {
        if parser.index + 1 < parser.pattern.count && parser.pattern[parser.index + 1] >= #char "0" && parser.pattern[parser.index + 1] <= #char "9" {
            if unicode_mode {
                parser.error = make_error(.INVALID_ESCAPE, "Legacy octal escape not allowed in unicode mode", escape_offset);
                return null;
            }
            octal_value := parse_legacy_octal_escape(parser);
            return make_codepoint_atom(parser, octal_value, active_flags);
        }
        parser.index += 1;
        return make_codepoint_atom(parser, 0, active_flags);
    }

    codepoint, success := parse_character_escape_value(parser, unicode_mode, false);
    if !success return null;
    return make_codepoint_atom(parser, codepoint, active_flags);
}

parse_legacy_octal_escape :: (parser: *Parser_State) -> u32 {
    value: u32 = 0;
    digits := 0;
    while parser.index < parser.pattern.count && digits < 3 {
        character := parser.pattern[parser.index];
        if character < #char "0" || character > #char "7" break;
        next_value := value * 8 + cast(u32) (character - #char "0");
        if next_value > 0xFF break;
        value = next_value;
        parser.index += 1;
        digits += 1;
    }
    if digits == 0 && parser.index < parser.pattern.count {
        value = cast(u32) parser.pattern[parser.index];
        parser.index += 1;
    }
    return value;
}

parse_character_escape_value :: (parser: *Parser_State, unicode_mode: bool, inside_class: bool) -> u32, bool {
    escape_offset := parser.index - 1;
    if parser.index >= parser.pattern.count {
        parser.error = make_error(.INVALID_ESCAPE, "Incomplete escape sequence", escape_offset);
        return 0, false;
    }

    character := parser.pattern[parser.index];
    if character == #char "t" { parser.index += 1; return 0x09, true; }
    if character == #char "n" { parser.index += 1; return 0x0A, true; }
    if character == #char "v" { parser.index += 1; return 0x0B, true; }
    if character == #char "f" { parser.index += 1; return 0x0C, true; }
    if character == #char "r" { parser.index += 1; return 0x0D, true; }
    if character == #char "b" && inside_class { parser.index += 1; return 0x08, true; }
    if character == #char "0" {
        if parser.index + 1 < parser.pattern.count && parser.pattern[parser.index + 1] >= #char "0" && parser.pattern[parser.index + 1] <= #char "9" {
            if unicode_mode {
                parser.error = make_error(.INVALID_ESCAPE, "Legacy octal escape in unicode mode", escape_offset);
                return 0, false;
            }
            return parse_legacy_octal_escape(parser), true;
        }
        parser.index += 1;
        return 0, true;
    }

    if character == #char "c" {
        if parser.index + 1 < parser.pattern.count {
            control_character := parser.pattern[parser.index + 1];
            if (control_character >= #char "a" && control_character <= #char "z") || (control_character >= #char "A" && control_character <= #char "Z") {
                parser.index += 2;
                return cast(u32) (control_character % 32), true;
            }
            if !unicode_mode && inside_class && ((control_character >= #char "0" && control_character <= #char "9") || control_character == #char "_") {
                parser.index += 2;
                return cast(u32) (control_character % 32), true;
            }
        }
        if unicode_mode {
            parser.error = make_error(.INVALID_ESCAPE, "Invalid control escape", escape_offset);
            return 0, false;
        }
        parser.index += 1;
        return #char "c", true;
    }

    if character == #char "x" {
        if parser.index + 2 < parser.pattern.count {
            high_digit, high_ok := parse_hex_digit(parser.pattern[parser.index + 1]);
            low_digit, low_ok := parse_hex_digit(parser.pattern[parser.index + 2]);
            if high_ok && low_ok {
                parser.index += 3;
                return (high_digit << 4) | low_digit, true;
            }
        }
        if unicode_mode {
            parser.error = make_error(.INVALID_ESCAPE, "Invalid hex escape", escape_offset);
            return 0, false;
        }
        parser.index += 1;
        return #char "x", true;
    }

    if character == #char "u" {
        if parser.index + 1 < parser.pattern.count && parser.pattern[parser.index + 1] == #char "{" {
            parser.index += 2;
            codepoint: u32 = 0;
            digit_count := 0;
            while parser.index < parser.pattern.count && parser.pattern[parser.index] != #char "}" {
                digit, ok := parse_hex_digit(parser.pattern[parser.index]);
                if !ok {
                    parser.error = make_error(.INVALID_ESCAPE, "Invalid unicode codepoint escape", escape_offset);
                    return 0, false;
                }
                if codepoint <= MAXIMUM_UNICODE_CODEPOINT {
                    codepoint = (codepoint << 4) | digit;
                }
                parser.index += 1;
                digit_count += 1;
            }
            if parser.index >= parser.pattern.count || digit_count == 0 || codepoint > MAXIMUM_UNICODE_CODEPOINT {
                parser.error = make_error(.INVALID_ESCAPE, "Invalid unicode codepoint escape", escape_offset);
                return 0, false;
            }
            parser.index += 1;
            return codepoint, true;
        }

        if parser.index + 4 < parser.pattern.count {
            value: u32 = 0;
            all_hex := true;
            for offset: 1..4 {
                digit, ok := parse_hex_digit(parser.pattern[parser.index + offset]);
                if !ok {
                    all_hex = false;
                    break;
                }
                value = (value << 4) | digit;
            }
            if all_hex {
                parser.index += 5;
                if value >= 0xD800 && value <= 0xDBFF && parser.index + 5 < parser.pattern.count && parser.pattern[parser.index] == #char "\\" && parser.pattern[parser.index + 1] == #char "u" {
                    low_value: u32 = 0;
                    low_ok := true;
                    for offset: 2..5 {
                        digit, ok := parse_hex_digit(parser.pattern[parser.index + offset]);
                        if !ok {
                            low_ok = false;
                            break;
                        }
                        low_value = (low_value << 4) | digit;
                    }
                    if low_ok && low_value >= 0xDC00 && low_value <= 0xDFFF {
                        parser.index += 6;
                        combined := 0x10000 + ((value - 0xD800) << 10) + (low_value - 0xDC00);
                        return combined, true;
                    }
                }
                return value, true;
            }
        }

        if unicode_mode {
            parser.error = make_error(.INVALID_ESCAPE, "Invalid unicode escape", escape_offset);
            return 0, false;
        }
        parser.index += 1;
        return #char "u", true;
    }

    codepoint, byte_length := decode_utf8_forward(parser.pattern, parser.index);
    if unicode_mode && parser.syntax == .ECMASCRIPT && !is_syntax_character(codepoint) && codepoint != #char "/" {
        if !(inside_class && codepoint == #char "-") {
            parser.error = make_error(.INVALID_ESCAPE, "Invalid identity escape in unicode mode", escape_offset);
            return 0, false;
        }
    }
    parser.index += byte_length;
    return codepoint, true;
}

is_syntax_character :: (codepoint: u32) -> bool {
    return codepoint == #char "^" || codepoint == #char "$" || codepoint == #char "\\" ||
           codepoint == #char "." || codepoint == #char "*" || codepoint == #char "+" ||
           codepoint == #char "?" || codepoint == #char "(" || codepoint == #char ")" ||
           codepoint == #char "[" || codepoint == #char "]" || codepoint == #char "{" ||
           codepoint == #char "}" || codepoint == #char "|";
}

parse_hex_digit :: (character: u8) -> u32, bool {
    if character >= #char "0" && character <= #char "9" return cast(u32) (character - #char "0"), true;
    if character >= #char "a" && character <= #char "f" return cast(u32) (character - #char "a" + 10), true;
    if character >= #char "A" && character <= #char "F" return cast(u32) (character - #char "A" + 10), true;
    return 0, false;
}

parse_unicode_property_escape :: (parser: *Parser_State, ranges: *[..] Codepoint_Range, negated: bool, unicode_mode: bool) -> bool {
    escape_offset := parser.index - 1;
    parser.index += 1;
    if parser.index >= parser.pattern.count || parser.pattern[parser.index] != #char "{" {
        parser.error = make_error(.INVALID_ESCAPE, "Expected '{' in unicode property escape", escape_offset);
        return false;
    }
    parser.index += 1;

    content_start := parser.index;
    while parser.index < parser.pattern.count && parser.pattern[parser.index] != #char "}" {
        parser.index += 1;
    }
    if parser.index >= parser.pattern.count {
        parser.error = make_error(.INVALID_ESCAPE, "Unclosed unicode property escape", escape_offset);
        return false;
    }
    content := slice(parser.pattern, content_start, parser.index - content_start);
    parser.index += 1;

    property_name := content;
    property_value := "";
    equals_index := -1;
    for 0..content.count-1 {
        if content[it] == #char "=" {
            equals_index = it;
            break;
        }
    }
    if equals_index != -1 {
        property_name = slice(content, 0, equals_index);
        property_value = slice(content, equals_index + 1, content.count - equals_index - 1);
    }

    if !append_unicode_property_ranges(ranges, property_name, property_value, negated, temp) {
        parser.error = make_error(.INVALID_ESCAPE, "Unsupported unicode property name", escape_offset);
        return false;
    }
    return true;
}

parse_character_class :: (parser: *Parser_State, active_flags: RegExp_Flags) -> *Expression_Node {
    start_offset := parser.index;
    parser.index += 1;

    negated := false;
    if parser.index < parser.pattern.count && parser.pattern[parser.index] == #char "^" {
        negated = true;
        parser.index += 1;
    }

    unicode_mode := (active_flags & (.UNICODE | .UNICODE_SETS)) != 0;
    unicode_sets_mode := (active_flags & .UNICODE_SETS) != 0;
    ignore_case := (active_flags & .IGNORE_CASE) != 0;

    ranges := parse_character_class_body(parser, start_offset, active_flags, unicode_mode, unicode_sets_mode, ignore_case);
    if parser.error.code != .NONE return null;

    if parser.index >= parser.pattern.count || parser.pattern[parser.index] != #char "]" {
        parser.error = make_error(.UNCLOSED_CHARACTER_CLASS, "Unclosed character class", start_offset);
        return null;
    }
    parser.index += 1;

    return make_character_class_node(parser, ranges, negated, ignore_case);
}

parse_character_class_body :: (parser: *Parser_State, start_offset: int, active_flags: RegExp_Flags, unicode_mode: bool, unicode_sets_mode: bool, ignore_case: bool) -> [..] Codepoint_Range {
    accumulated: [..] Codepoint_Range;
    accumulated.allocator = temp;

    current_operand: [..] Codepoint_Range;
    current_operand.allocator = temp;
    pending_operation: u8 = 0;

    while parser.index < parser.pattern.count && parser.pattern[parser.index] != #char "]" {
        if unicode_sets_mode && parser.index + 1 < parser.pattern.count {
            first_byte := parser.pattern[parser.index];
            second_byte := parser.pattern[parser.index + 1];
            if (first_byte == #char "-" && second_byte == #char "-") || (first_byte == #char "&" && second_byte == #char "&") {
                apply_class_set_operation(*accumulated, *current_operand, pending_operation);
                pending_operation = first_byte;
                parser.index += 2;
                continue;
            }
        }

        if unicode_sets_mode && parser.pattern[parser.index] == #char "[" {
            nested_node := parse_character_class(parser, active_flags);
            if parser.error.code != .NONE return accumulated;
            for nested_node.ranges array_add(*current_operand, it);
            continue;
        }

        first_is_class := false;
        first_value: u32 = 0;
        first_offset := parser.index;

        if parser.pattern[parser.index] == #char "\\" {
            parser.index += 1;
            if parser.index >= parser.pattern.count {
                parser.error = make_error(.INVALID_ESCAPE, "Trailing backslash in character class", first_offset);
                return accumulated;
            }
            escape_character := parser.pattern[parser.index];
            if escape_character == #char "d" || escape_character == #char "D" ||
               escape_character == #char "w" || escape_character == #char "W" ||
               escape_character == #char "s" || escape_character == #char "S" {
                parser.index += 1;
                append_shorthand_ranges(*current_operand, escape_character);
                first_is_class = true;
            } else if escape_character == #char "p" || escape_character == #char "P" {
                success := parse_unicode_property_escape(parser, *current_operand, escape_character == #char "P", unicode_mode);
                if !success return accumulated;
                first_is_class = true;
            } else {
                value, ok := parse_character_escape_value(parser, unicode_mode, true);
                if !ok return accumulated;
                first_value = value;
            }
        } else {
            codepoint, byte_length := decode_utf8_forward(parser.pattern, parser.index);
            parser.index += byte_length;
            first_value = codepoint;
        }

        if first_is_class {
            continue;
        }

        if parser.index + 1 < parser.pattern.count && parser.pattern[parser.index] == #char "-" && parser.pattern[parser.index + 1] != #char "]" && !(unicode_sets_mode && parser.pattern[parser.index + 1] == #char "-") {
            dash_offset := parser.index;
            parser.index += 1;

            second_is_class := false;
            second_value: u32 = 0;
            if parser.pattern[parser.index] == #char "\\" {
                parser.index += 1;
                if parser.index >= parser.pattern.count {
                    parser.error = make_error(.INVALID_ESCAPE, "Trailing backslash in character range", dash_offset);
                    return accumulated;
                }
                escape_character := parser.pattern[parser.index];
                if escape_character == #char "d" || escape_character == #char "D" ||
                   escape_character == #char "w" || escape_character == #char "W" ||
                   escape_character == #char "s" || escape_character == #char "S" ||
                   escape_character == #char "p" || escape_character == #char "P" {
                    if unicode_mode {
                        parser.error = make_error(.INVALID_CHARACTER_CLASS, "Character class escape in range", dash_offset);
                        return accumulated;
                    }
                    array_add(*current_operand, .{ low = first_value, high = first_value });
                    array_add(*current_operand, .{ low = #char "-", high = #char "-" });
                    if escape_character == #char "p" || escape_character == #char "P" {
                        success := parse_unicode_property_escape(parser, *current_operand, escape_character == #char "P", unicode_mode);
                        if !success return accumulated;
                    } else {
                        parser.index += 1;
                        append_shorthand_ranges(*current_operand, escape_character);
                    }
                    second_is_class = true;
                } else {
                    value, ok := parse_character_escape_value(parser, unicode_mode, true);
                    if !ok return accumulated;
                    second_value = value;
                }
            } else {
                codepoint, byte_length := decode_utf8_forward(parser.pattern, parser.index);
                parser.index += byte_length;
                second_value = codepoint;
            }

            if !second_is_class {
                if first_value > second_value {
                    parser.error = make_error(.INVALID_CHARACTER_CLASS, "Range out of order in character class", first_offset);
                    return accumulated;
                }
                array_add(*current_operand, .{ low = first_value, high = second_value });
            }
        } else {
            array_add(*current_operand, .{ low = first_value, high = first_value });
        }
    }

    apply_class_set_operation(*accumulated, *current_operand, pending_operation);
    return accumulated;
}

apply_class_set_operation :: (accumulated: *[..] Codepoint_Range, operand: *[..] Codepoint_Range, operation: u8) {
    normalize_codepoint_ranges(operand);
    if operation == 0 {
        for operand.* array_add(accumulated, it);
    } else if operation == #char "-" {
        normalize_codepoint_ranges(accumulated);
        updated := subtract_codepoint_ranges(accumulated.*, operand.*, temp);
        accumulated.* = updated;
    } else if operation == #char "&" {
        normalize_codepoint_ranges(accumulated);
        updated := intersect_codepoint_ranges(accumulated.*, operand.*, temp);
        accumulated.* = updated;
    }
    operand.count = 0;
}

append_shorthand_ranges :: (ranges: *[..] Codepoint_Range, escape_character: u8) {
    if escape_character == #char "d" {
        append_digit_ranges(ranges);
    } else if escape_character == #char "D" {
        base: [..] Codepoint_Range;
        base.allocator = temp;
        append_digit_ranges(*base);
        normalize_codepoint_ranges(*base);
        inverted := negate_codepoint_ranges(base, MAXIMUM_UNICODE_CODEPOINT, temp);
        for inverted array_add(ranges, it);
    } else if escape_character == #char "w" {
        append_word_ranges(ranges);
    } else if escape_character == #char "W" {
        base: [..] Codepoint_Range;
        base.allocator = temp;
        append_word_ranges(*base);
        normalize_codepoint_ranges(*base);
        inverted := negate_codepoint_ranges(base, MAXIMUM_UNICODE_CODEPOINT, temp);
        for inverted array_add(ranges, it);
    } else if escape_character == #char "s" {
        append_whitespace_ranges(ranges);
    } else if escape_character == #char "S" {
        base: [..] Codepoint_Range;
        base.allocator = temp;
        append_whitespace_ranges(*base);
        normalize_codepoint_ranges(*base);
        inverted := negate_codepoint_ranges(base, MAXIMUM_UNICODE_CODEPOINT, temp);
        for inverted array_add(ranges, it);
    }
}

make_shorthand_class_node :: (parser: *Parser_State, escape_character: u8) -> *Expression_Node {
    ranges: [..] Codepoint_Range;
    ranges.allocator = temp;
    append_shorthand_ranges(*ranges, escape_character);
    return make_character_class_node(parser, ranges, false, false);
}

make_character_class_node :: (parser: *Parser_State, input_ranges: [..] Codepoint_Range, negated: bool, fold_case: bool) -> *Expression_Node {
    working: [..] Codepoint_Range;
    working.allocator = temp;

    unicode_mode := (parser.flags & (.UNICODE | .UNICODE_SETS)) != 0;
    if fold_case {
        for input_ranges {
            append_case_folded_ranges(*working, it.low, it.high, unicode_mode);
        }
    } else {
        for input_ranges array_add(*working, it);
    }

    normalize_codepoint_ranges(*working);

    final_ranges: [..] Codepoint_Range;
    final_ranges.allocator = parser.allocator;

    if negated {
        inverted := negate_codepoint_ranges(working, MAXIMUM_UNICODE_CODEPOINT, parser.allocator);
        final_ranges = inverted;
    } else {
        for working array_add(*final_ranges, it);
    }

    node := allocate_node(parser.allocator, .CHARACTER_CLASS);
    node.ranges = final_ranges;
    node.is_ascii_only = true;
    for final_ranges {
        if it.high > 0x7F {
            node.is_ascii_only = false;
            break;
        }
    }
    return node;
}

make_codepoint_atom :: (parser: *Parser_State, codepoint: u32, active_flags: RegExp_Flags) -> *Expression_Node {
    if (active_flags & .IGNORE_CASE) != 0 {
        unicode_mode := (active_flags & (.UNICODE | .UNICODE_SETS)) != 0;
        folded: [..] Codepoint_Range;
        folded.allocator = temp;
        append_case_folded_ranges(*folded, codepoint, codepoint, unicode_mode);
        normalize_codepoint_ranges(*folded);
        if folded.count > 1 || folded[0].low != folded[0].high {
            return make_character_class_node(parser, folded, false, false);
        }
    }

    encoded: [4] u8;
    length := encode_utf8(codepoint, *encoded);
    storage := cast(*u8) alloc(length,, parser.allocator);
    memcpy(storage, encoded.data, length);

    node := allocate_node(parser.allocator, .LITERAL);
    node.literal = string.{ data = storage, count = length };
    node.is_ascii_only = codepoint <= 0x7F;
    return node;
}

parse_optional_quantifier :: (parser: *Parser_State) -> has_quantifier: bool, minimum_repeat: int, maximum_repeat: int, greedy: bool {
    if parser.index >= parser.pattern.count return false, 1, 1, true;

    character := parser.pattern[parser.index];
    minimum_repeat := 1;
    maximum_repeat := 1;
    matched := false;

    if character == #char "*" {
        parser.index += 1;
        minimum_repeat = 0;
        maximum_repeat = -1;
        matched = true;
    } else if character == #char "+" {
        parser.index += 1;
        minimum_repeat = 1;
        maximum_repeat = -1;
        matched = true;
    } else if character == #char "?" {
        parser.index += 1;
        minimum_repeat = 0;
        maximum_repeat = 1;
        matched = true;
    } else if character == #char "{" {
        is_quantifier, consumed, minimum_value, maximum_value, has_error := parse_braced_quantifier(parser.pattern, parser.index);
        if is_quantifier {
            if has_error {
                parser.error = make_error(.INVALID_QUANTIFIER, "Quantifier minimum greater than maximum", parser.index);
                return false, 0, 0, true;
            }
            parser.index += consumed;
            minimum_repeat = minimum_value;
            maximum_repeat = maximum_value;
            matched = true;
        }
    }

    if !matched return false, 1, 1, true;

    greedy := true;
    if parser.index < parser.pattern.count && parser.pattern[parser.index] == #char "?" {
        greedy = false;
        parser.index += 1;
    }

    if parser.index < parser.pattern.count {
        next := parser.pattern[parser.index];
        if next == #char "*" || next == #char "+" || next == #char "?" {
            parser.error = make_error(.INVALID_QUANTIFIER, "Unexpected consecutive quantifier", parser.index);
            return false, 0, 0, true;
        }
        if next == #char "{" {
            is_quantifier, _, _, _, _ := parse_braced_quantifier(parser.pattern, parser.index);
            if is_quantifier {
                parser.error = make_error(.INVALID_QUANTIFIER, "Unexpected consecutive quantifier", parser.index);
                return false, 0, 0, true;
            }
        }
    }

    return true, minimum_repeat, maximum_repeat, greedy;
}

parse_braced_quantifier :: (pattern: string, start_index: int) -> is_quantifier: bool, consumed: int, minimum_value: int, maximum_value: int, has_error: bool {
    if start_index >= pattern.count || pattern[start_index] != #char "{" return false, 0, 0, 0, false;
    cursor := start_index + 1;
    if cursor >= pattern.count || pattern[cursor] < #char "0" || pattern[cursor] > #char "9" return false, 0, 0, 0, false;

    minimum_value := 0;
    while cursor < pattern.count && pattern[cursor] >= #char "0" && pattern[cursor] <= #char "9" {
        if minimum_value < 1000000 minimum_value = minimum_value * 10 + cast(int) (pattern[cursor] - #char "0");
        cursor += 1;
    }

    if cursor < pattern.count && pattern[cursor] == #char "}" {
        return true, (cursor + 1) - start_index, minimum_value, minimum_value, false;
    }

    if cursor < pattern.count && pattern[cursor] == #char "," {
        cursor += 1;
        if cursor < pattern.count && pattern[cursor] == #char "}" {
            return true, (cursor + 1) - start_index, minimum_value, -1, false;
        }
        if cursor < pattern.count && pattern[cursor] >= #char "0" && pattern[cursor] <= #char "9" {
            maximum_value := 0;
            while cursor < pattern.count && pattern[cursor] >= #char "0" && pattern[cursor] <= #char "9" {
                if maximum_value < 1000000 maximum_value = maximum_value * 10 + cast(int) (pattern[cursor] - #char "0");
                cursor += 1;
            }
            if cursor < pattern.count && pattern[cursor] == #char "}" {
                return true, (cursor + 1) - start_index, minimum_value, maximum_value, minimum_value > maximum_value;
            }
        }
    }

    return false, 0, 0, 0, false;
}

normalize_expression :: (node: *Expression_Node, allocator: Allocator) -> *Expression_Node {
    if !node return allocate_node(allocator, .EMPTY);

    if #complete node.kind == {
        case .EMPTY; #through;
        case .LITERAL; #through;
        case .CHARACTER_CLASS; #through;
        case .ANY_CHARACTER; #through;
        case .ASSERTION; #through;
        case .BACKREFERENCE;
            return node;

        case .CAPTURE;
            node.child = normalize_expression(node.child, allocator);
            return node;

        case .LOOKAROUND;
            node.child = normalize_expression(node.child, allocator);
            return node;

        case .REPETITION;
            if node.minimum_repeat == 0 && node.maximum_repeat == 0 {
                return allocate_node(allocator, .EMPTY);
            }
            node.child = normalize_expression(node.child, allocator);
            if node.minimum_repeat == 1 && node.maximum_repeat == 1 {
                return node.child;
            }
            return node;

        case .SEQUENCE;
            flattened: [..] *Expression_Node;
            flattened.allocator = temp;
            for node.children {
                normalized_child := normalize_expression(it, allocator);
                if normalized_child.kind == .EMPTY continue;
                if normalized_child.kind == .SEQUENCE {
                    for subchild: normalized_child.children array_add(*flattened, subchild);
                } else {
                    array_add(*flattened, normalized_child);
                }
            }

            merged: [..] *Expression_Node;
            merged.allocator = temp;
            index := 0;
            while index < flattened.count {
                current := flattened[index];
                if current.kind == .LITERAL {
                    literal_end := index + 1;
                    total_bytes := current.literal.count;
                    while literal_end < flattened.count && flattened[literal_end].kind == .LITERAL {
                        total_bytes += flattened[literal_end].literal.count;
                        literal_end += 1;
                    }
                    if literal_end > index + 1 {
                        buffer := cast(*u8) alloc(total_bytes,, allocator);
                        write_offset := 0;
                        ascii_only := true;
                        for literal_index: index..literal_end-1 {
                            part := flattened[literal_index].literal;
                            memcpy(buffer + write_offset, part.data, part.count);
                            write_offset += part.count;
                            if !flattened[literal_index].is_ascii_only ascii_only = false;
                        }
                        combined := allocate_node(allocator, .LITERAL);
                        combined.literal = string.{ data = buffer, count = total_bytes };
                        combined.is_ascii_only = ascii_only;
                        array_add(*merged, combined);
                        index = literal_end;
                        continue;
                    }
                }
                array_add(*merged, current);
                index += 1;
            }

            if merged.count == 0 return allocate_node(allocator, .EMPTY);
            if merged.count == 1 return merged[0];
            result := allocate_node(allocator, .SEQUENCE);
            result.children = NewArray(merged.count, *Expression_Node,, allocator);
            for merged result.children[it_index] = it;
            return result;

        case .ALTERNATION;
            flattened: [..] *Expression_Node;
            flattened.allocator = temp;
            for node.children {
                normalized_child := normalize_expression(it, allocator);
                if normalized_child.kind == .ALTERNATION {
                    for subchild: normalized_child.children array_add(*flattened, subchild);
                } else {
                    array_add(*flattened, normalized_child);
                }
            }
            if flattened.count == 0 return allocate_node(allocator, .EMPTY);
            if flattened.count == 1 return flattened[0];
            result := allocate_node(allocator, .ALTERNATION);
            result.children = NewArray(flattened.count, *Expression_Node,, allocator);
            for flattened result.children[it_index] = it;
            return result;
    }
}

compute_capabilities_and_lengths :: (node: *Expression_Node, analysis: *Expression_Analysis, inside_repeat: bool) {
    if !node return;

    if #complete node.kind == {
        case .EMPTY;
            return;

        case .LITERAL;
            if !node.is_ascii_only analysis.capabilities |= .HAS_NON_ASCII;
            analysis.minimum_match_length += node.literal.count;
            if analysis.maximum_match_length >= 0 analysis.maximum_match_length += node.literal.count;

        case .CHARACTER_CLASS;
            if !node.is_ascii_only analysis.capabilities |= .HAS_NON_ASCII;
            if node.ranges.count > 0 {
                minimum_bytes := utf8_encoded_length(node.ranges[0].low);
                maximum_bytes := utf8_encoded_length(node.ranges[node.ranges.count - 1].high);
                analysis.minimum_match_length += minimum_bytes;
                if analysis.maximum_match_length >= 0 analysis.maximum_match_length += maximum_bytes;
            }

        case .ANY_CHARACTER;
            analysis.capabilities |= .HAS_NON_ASCII;
            analysis.minimum_match_length += 1;
            if analysis.maximum_match_length >= 0 analysis.maximum_match_length += 4;

        case .ASSERTION;
            if node.assertion_kind == {
                case .START_OF_INPUT;    analysis.capabilities |= .HAS_START_ANCHOR;
                case .END_OF_INPUT;      analysis.capabilities |= .HAS_END_ANCHOR;
                case .START_OF_LINE;     analysis.capabilities |= .HAS_MULTILINE_ANCHOR;
                case .END_OF_LINE;       analysis.capabilities |= .HAS_MULTILINE_ANCHOR;
                case .WORD_BOUNDARY;     analysis.capabilities |= .HAS_WORD_BOUNDARY;
                case .NON_WORD_BOUNDARY; analysis.capabilities |= .HAS_WORD_BOUNDARY;
            }

        case .BACKREFERENCE;
            analysis.capabilities |= .HAS_BACKREFERENCE;
            analysis.maximum_match_length = -1;

        case .LOOKAROUND;
            analysis.capabilities |= .HAS_LOOKAROUND;
            child_analysis: Expression_Analysis;
            compute_capabilities_and_lengths(node.child, *child_analysis, false);

        case .CAPTURE;
            analysis.capabilities |= .HAS_CAPTURES;
            if inside_repeat && expression_can_match_empty(node.child) {
                analysis.capabilities |= .HAS_NULLABLE_REPEAT_CAPTURE;
            }
            compute_capabilities_and_lengths(node.child, analysis, inside_repeat);

        case .REPETITION;
            if !node.greedy analysis.capabilities |= .HAS_LAZY_QUANTIFIER;
            child_analysis: Expression_Analysis;
            compute_capabilities_and_lengths(node.child, *child_analysis, true);
            analysis.capabilities |= child_analysis.capabilities;
            if expression_contains_capture(node.child) && (node.maximum_repeat == -1 || node.maximum_repeat > 1) {
                analysis.capabilities |= .HAS_REPEATED_CAPTURE;
                if expression_can_match_empty(node.child) {
                    analysis.capabilities |= .HAS_NULLABLE_REPEAT_CAPTURE;
                }
            }
            if node.minimum_repeat > 0 {
                analysis.minimum_match_length += child_analysis.minimum_match_length * node.minimum_repeat;
            }
            if node.maximum_repeat == -1 || child_analysis.maximum_match_length == -1 {
                analysis.maximum_match_length = -1;
            } else if analysis.maximum_match_length >= 0 {
                analysis.maximum_match_length += child_analysis.maximum_match_length * node.maximum_repeat;
            }

        case .SEQUENCE;
            for node.children {
                compute_capabilities_and_lengths(it, analysis, inside_repeat);
            }

        case .ALTERNATION;
            analysis.capabilities |= .HAS_PRIORITY_ALTERNATION;
            minimum_length := -1;
            maximum_length := 0;
            unbounded := false;
            for node.children {
                branch_analysis: Expression_Analysis;
                compute_capabilities_and_lengths(it, *branch_analysis, inside_repeat);
                analysis.capabilities |= branch_analysis.capabilities;
                if minimum_length == -1 || branch_analysis.minimum_match_length < minimum_length {
                    minimum_length = branch_analysis.minimum_match_length;
                }
                if branch_analysis.maximum_match_length == -1 {
                    unbounded = true;
                } else if branch_analysis.maximum_match_length > maximum_length {
                    maximum_length = branch_analysis.maximum_match_length;
                }
            }
            if minimum_length > 0 analysis.minimum_match_length += minimum_length;
            if unbounded {
                analysis.maximum_match_length = -1;
            } else if analysis.maximum_match_length >= 0 {
                analysis.maximum_match_length += maximum_length;
            }
    }
}

utf8_encoded_length :: (codepoint: u32) -> int {
    if codepoint <= 0x7F return 1;
    if codepoint <= 0x7FF return 2;
    if codepoint <= 0xFFFF return 3;
    return 4;
}

extract_prefilter :: (root: *Expression_Node, capabilities: RegExp_Capabilities, allocator: Allocator) -> RegExp_Prefilter {
    prefilter: RegExp_Prefilter;
    if !root return prefilter;

    unwrapped := root;
    while unwrapped.kind == .CAPTURE unwrapped = unwrapped.child;

    if unwrapped.kind == .LITERAL && unwrapped.literal.count > 0 {
        prefilter.kind = .EXACT_LITERAL;
        prefilter.literal = unwrapped.literal;
        prefilter.first_bytes[0] = unwrapped.literal[0];
        return prefilter;
    }

    if unwrapped.kind == .ALTERNATION && unwrapped.children.count >= 2 && unwrapped.children.count <= 64 {
        all_literals := true;
        for unwrapped.children {
            branch := it;
            if branch.kind != .LITERAL || branch.literal.count == 0 {
                all_literals = false;
                break;
            }
        }
        if all_literals {
            prefilter.kind = .EXACT_LITERAL_SET;
            prefilter.literals = NewArray(unwrapped.children.count, string,, allocator);
            for unwrapped.children {
                prefilter.literals[it_index] = it.literal;
            }
            build_teddy_tables(*prefilter, allocator);
            return prefilter;
        }
    }

    prefix_literal := extract_required_prefix(root);
    if prefix_literal.count >= 2 {
        prefilter.kind = .PREFIX_LITERAL;
        prefilter.literal = prefix_literal;
        prefilter.first_bytes[0] = prefix_literal[0];
        return prefilter;
    }

    inner_literal, inner_offset := extract_best_inner_literal(root);
    if inner_literal.count >= 3 && inner_offset >= 0 {
        prefilter.kind = .INNER_LITERAL;
        prefilter.literal = inner_literal;
        prefilter.inner_minimum_offset = inner_offset;
        return prefilter;
    }

    bitmap: [4] u64;
    if collect_first_bytes(root, *bitmap) {
        unique_bytes: [4] u8;
        unique_count := 0;
        for word_index: 0..3 {
            word := bitmap[word_index];
            for bit_index: 0..63 {
                if (word & ((cast(u64) 1) << bit_index)) != 0 {
                    if unique_count < 4 {
                        unique_bytes[unique_count] = cast(u8) (word_index * 64 + bit_index);
                    }
                    unique_count += 1;
                }
            }
        }
        if unique_count == 1 {
            prefilter.kind = .FIRST_BYTE;
            prefilter.first_bytes[0] = unique_bytes[0];
            return prefilter;
        }
        if unique_count == 2 {
            prefilter.kind = .FIRST_TWO_BYTES;
            prefilter.first_bytes[0] = unique_bytes[0];
            prefilter.first_bytes[1] = unique_bytes[1];
            return prefilter;
        }
        if unique_count == 3 {
            prefilter.kind = .FIRST_THREE_BYTES;
            prefilter.first_bytes[0] = unique_bytes[0];
            prefilter.first_bytes[1] = unique_bytes[1];
            prefilter.first_bytes[2] = unique_bytes[2];
            return prefilter;
        }
        if unique_count > 3 && unique_count <= 96 {
            prefilter.kind = .FIRST_BYTE_BITMAP;
            prefilter.first_byte_bitmap = bitmap;
            return prefilter;
        }
    }

    return prefilter;
}

extract_required_prefix :: (node: *Expression_Node) -> string {
    if !node return "";
    if node.kind == .LITERAL return node.literal;
    if node.kind == .CAPTURE return extract_required_prefix(node.child);
    if node.kind == .REPETITION && node.minimum_repeat >= 1 return extract_required_prefix(node.child);
    if node.kind == .SEQUENCE {
        for node.children {
            if it.kind == .ASSERTION continue;
            prefix := extract_required_prefix(it);
            if prefix.count > 0 return prefix;
            return "";
        }
    }
    return "";
}

extract_best_inner_literal :: (node: *Expression_Node) -> string, int {
    best_literal := "";
    best_offset := -1;
    best_score := -1;

    scan_inner_literals(node, 0, true, *best_literal, *best_offset, *best_score);
    return best_literal, best_offset;
}

scan_inner_literals :: (node: *Expression_Node, current_minimum_offset: int, exact_offset_known: bool, best_literal: *string, best_offset: *int, best_score: *int) {
    if !node return;
    if node.kind == .CAPTURE {
        scan_inner_literals(node.child, current_minimum_offset, exact_offset_known, best_literal, best_offset, best_score);
        return;
    }
    if node.kind == .LITERAL && node.literal.count > 0 {
        score := literal_rarity_score(node.literal);
        if score > best_score.* {
            best_score.* = score;
            best_literal.* = node.literal;
            best_offset.* = current_minimum_offset;
        }
        return;
    }
    if node.kind == .REPETITION && node.minimum_repeat >= 1 {
        scan_inner_literals(node.child, current_minimum_offset, exact_offset_known, best_literal, best_offset, best_score);
        return;
    }
    if node.kind == .SEQUENCE {
        offset := current_minimum_offset;
        for node.children {
            scan_inner_literals(it, offset, exact_offset_known, best_literal, best_offset, best_score);
            child_analysis: Expression_Analysis;
            compute_capabilities_and_lengths(it, *child_analysis, false);
            offset += child_analysis.minimum_match_length;
        }
    }
}

literal_rarity_score :: (literal: string) -> int {
    score := literal.count * 4;
    for 0..literal.count-1 {
        byte_value := literal[it];
        if byte_value == #char "@" || byte_value == #char ":" || byte_value == #char "/" || byte_value == #char "." || byte_value == #char "#" || byte_value == #char "$" || byte_value == #char "%" {
            score += 6;
        }
    }
    return score;
}

collect_first_bytes :: (node: *Expression_Node, bitmap: *[4] u64) -> bool {
    if !node return false;
    if #complete node.kind == {
        case .EMPTY;
            return false;
        case .LITERAL;
            if node.literal.count == 0 return false;
            set_bitmap_bit(bitmap, node.literal[0]);
            return true;
        case .CHARACTER_CLASS;
            if node.ranges.count == 0 return false;
            for node.ranges {
                if it.low <= 0x7F {
                    high := min(it.high, cast(u32) 0x7F);
                    codepoint := it.low;
                    while codepoint <= high {
                        set_bitmap_bit(bitmap, cast(u8) codepoint);
                        codepoint += 1;
                    }
                } else if it.low <= 0x7FF {
                    lead_low := cast(u8) (0xC0 | (it.low >> 6));
                    lead_high := cast(u8) (0xC0 | (min(it.high, cast(u32) 0x7FF) >> 6));
                    lead := cast(u32) lead_low;
                    while lead <= cast(u32) lead_high {
                        set_bitmap_bit(bitmap, cast(u8) lead);
                        lead += 1;
                    }
                } else if it.low <= 0xFFFF {
                    lead_low := cast(u8) (0xE0 | (it.low >> 12));
                    lead_high := cast(u8) (0xE0 | (min(it.high, cast(u32) 0xFFFF) >> 12));
                    lead := cast(u32) lead_low;
                    while lead <= cast(u32) lead_high {
                        set_bitmap_bit(bitmap, cast(u8) lead);
                        lead += 1;
                    }
                } else {
                    lead_low := cast(u8) (0xF0 | (it.low >> 18));
                    lead_high := cast(u8) (0xF0 | (min(it.high, cast(u32) MAXIMUM_UNICODE_CODEPOINT) >> 18));
                    lead := cast(u32) lead_low;
                    while lead <= cast(u32) lead_high {
                        set_bitmap_bit(bitmap, cast(u8) lead);
                        lead += 1;
                    }
                }
            }
            return true;
        case .ANY_CHARACTER;
            return false;
        case .ASSERTION;
            return false;
        case .BACKREFERENCE;
            return false;
        case .LOOKAROUND;
            return false;
        case .CAPTURE;
            return collect_first_bytes(node.child, bitmap);
        case .REPETITION;
            if node.minimum_repeat == 0 return false;
            return collect_first_bytes(node.child, bitmap);
        case .SEQUENCE;
            for node.children {
                if it.kind == .ASSERTION || it.kind == .LOOKAROUND continue;
                if collect_first_bytes(it, bitmap) return true;
                if !expression_can_match_empty(it) return false;
            }
            return false;
        case .ALTERNATION;
            for node.children {
                if !collect_first_bytes(it, bitmap) return false;
            }
            return true;
    }
}

set_bitmap_bit :: inline (bitmap: *[4] u64, byte_value: u8) #no_abc {
    word_index := byte_value >> 6;
    bit_index := byte_value & 63;
    bitmap.*[word_index] |= (cast(u64) 1) << bit_index;
}

Parser_State :: struct {
    pattern: string;
    index: int;
    flags: RegExp_Flags;
    syntax: RegExp_Syntax;
    allocator: Allocator;
    capture_count: int;
    total_capture_count: int;
    named_captures: [..] Named_Capture;
    pending_backreferences: [..] Pending_Backreference;
    scopes: [..] Named_Capture_Scope;
    error: RegExp_Error;
}

Pending_Backreference :: struct {
    node: *Expression_Node;
    name: string;
    offset: int;
    ignore_case: bool;
}

Named_Capture_Scope :: struct {
    current_branch_names: [..] string;
    all_branch_names: [..] string;
}
