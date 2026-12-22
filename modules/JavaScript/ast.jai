build_ast :: (code: string, tokens: [] Token, is_strict: bool = false, allow_module_declarations: bool = true, allow_new_target: bool = false, allow_super_property: bool = false, allow_super_call: bool = false) -> *Ast_Program {
    parser := Parser.{
        code                      = code,
        tokens                    = tokens,
        is_strict                 = is_strict || has_use_strict_directive(tokens),
        allow_module_declarations = allow_module_declarations,
        allow_new_target          = allow_new_target,
        allow_super_property      = allow_super_property,
        allow_super_call          = allow_super_call,
    };

    program := new_node(*parser, Ast_Program);
    program.kind = .PROGRAM;

    while !is_at_end(*parser) {
        if parser.has_error break;
        statement := parse_statement(*parser);

        if statement array_add(*program.statements, statement);

        skip_whitespace_and_comments(*parser);
    }

    if parser.has_error {
        program.has_error = true;
        program.error_message = parser.error_message;
    }

    return program;
}

Ast_Kind :: enum {
    PROGRAM;
    VARIABLE_DECLARATION;
    VARIABLE_DECLARATOR;
    BINARY_EXPRESSION;
    LITERAL_NUMBER;
    LITERAL_BIGINT;
    LITERAL_STRING;
    LITERAL_REGEXP;
    IDENTIFIER;
    FUNCTION_DECLARATION;
    CALL_EXPRESSION;
    EXPRESSION_STATEMENT;
    BLOCK_STATEMENT;
    RETURN_STATEMENT;
    ARRAY_LITERAL;
    MEMBER_EXPRESSION;
    OBJECT_LITERAL;
    NEW_EXPRESSION;
    FUNCTION_EXPRESSION;
    ASSIGNMENT_EXPRESSION;
    IF_STATEMENT;
    THROW_STATEMENT;
    WHILE_STATEMENT;
    FOR_STATEMENT;
    UNARY_EXPRESSION;
    YIELD_EXPRESSION;
    AWAIT_EXPRESSION;
    THIS_EXPRESSION;
    IMPORT_STATEMENT;
    IMPORT_EXPRESSION;
    EXPORT_STATEMENT;
    TRY_STATEMENT;
    FOR_OF_STATEMENT;
    FOR_IN_STATEMENT;
    BREAK_STATEMENT;
    CONTINUE_STATEMENT;
    DO_WHILE_STATEMENT;
    WITH_STATEMENT;
    UPDATE_EXPRESSION;
    LOGICAL_EXPRESSION;
    SWITCH_STATEMENT;
    CASE_CLAUSE;
    ARROW_FUNCTION_EXPRESSION;
    CONDITIONAL_EXPRESSION;
    TEMPLATE_LITERAL;
    SPREAD_ELEMENT;
    CLASS_DECLARATION;
    CLASS_EXPRESSION;
    CLASS_BODY;
    METHOD_DEFINITION;
    SUPER_EXPRESSION;
    NEW_TARGET_EXPRESSION;
    LABELED_STATEMENT;
    EMPTY_STATEMENT;
}

Ast_Spread_Element :: struct {
    using base: Ast_Node;
    argument: *Ast_Node;
}

Ast_Node :: struct {
    kind:   Ast_Kind;
    line:   int;
    column: int;
}

Ast_Template_Literal :: struct {
    using base: Ast_Node;
    quasis:      [..] string;
    expressions: [..] *Ast_Node;
}

Ast_Conditional_Expression :: struct {
    using base: Ast_Node;

    test:       *Ast_Node;
    consequent: *Ast_Node;
    alternate:  *Ast_Node;
}

Ast_Labeled_Statement :: struct {
    using base: Ast_Node;
    label: string;
    body:  *Ast_Node;
}

Ast_Break_Statement :: struct {
    using base: Ast_Node;
    label: string;
}

Ast_Continue_Statement :: struct {
    using base: Ast_Node;
    label: string;
}

Ast_Program :: struct {
    using node: Ast_Node;

    statements: [..] *Ast_Node;

    has_error: bool;
    error_message: string;
}

Ast_If_Statement :: struct {
    using base: Ast_Node;

    condition:   *Ast_Node;
    then_branch: *Ast_Node;
    else_branch: *Ast_Node;
}

Ast_While_Statement :: struct {
    using base: Ast_Node;

    condition: *Ast_Node;
    body:      *Ast_Node;
}

Ast_Do_While_Statement :: struct {
    using base: Ast_Node;

    body:      *Ast_Node;
    condition: *Ast_Node;
}

Ast_With_Statement :: struct {
    using base: Ast_Node;

    object:    *Ast_Node;
    body:      *Ast_Node;
}

Ast_For_Statement :: struct {
    using base: Ast_Node;

    init:      *Ast_Node;
    condition: *Ast_Node;
    update:    *Ast_Node;
    body:      *Ast_Node;
}

Ast_For_Of_Statement :: struct {
    using base: Ast_Node;

    left:  *Ast_Node;
    right: *Ast_Node;
    body:  *Ast_Node;
}

Ast_For_In_Statement :: struct {
    using base: Ast_Node;

    left:  *Ast_Node;
    right: *Ast_Node;
    body:  *Ast_Node;
}

Ast_Throw_Statement :: struct {
    using base: Ast_Node;

    argument: *Ast_Node;
}

Ast_Variable_Declarator :: struct {
    using base: Ast_Node;

    identifier:       *Ast_Node;
    init:             *Ast_Node;
}

Ast_Variable_Declaration :: struct {
    using base: Ast_Node;

    declaration_type: string;
    declarations:     [..] *Ast_Variable_Declarator;
}

Ast_Binary_Expression :: struct {
    using base: Ast_Node;

    left:  *Ast_Node;
    right: *Ast_Node;

    op: string;
}

Ast_Literal_Number :: struct {
    using base: Ast_Node;

    value: float64;
    text:  string;
}

Ast_Literal_BigInt :: struct {
    using #as base: Ast_Node;
    digits_text: string;
    text:        string;
}

Ast_Literal_String :: struct {
    using #as base: Ast_Node;

    value:            string;
    raw:              string;
    is_parenthesized: bool;
}

Ast_Literal_RegExp :: struct {
    using #as base: Ast_Node;

    pattern: string;
    flags: string;
}

Ast_Identifier :: struct {
    using base: Ast_Node;

    name:                   string;
    is_sequence_expression: bool;
}

Ast_Array_Literal :: struct {
    using base: Ast_Node;

    elements: [..] *Ast_Node;
}

Ast_Object_Property_Flags :: enum_flags u8 {
    SPREAD;
    COMPUTED;
    GETTER;
    SETTER;
    METHOD;
}

Ast_Object_Property :: struct {
    key:            string;
    key_expression: *Ast_Node;
    value:          *Ast_Node;
    flags:          Ast_Object_Property_Flags;
}

Ast_Object_Literal :: struct {
    using base: Ast_Node;

    properties: [..] Ast_Object_Property;
}

Ast_Member_Expression :: struct {
    using base: Ast_Node;

    object:   *Ast_Node;
    property: *Ast_Node;

    computed: bool;
}

Ast_Function_Declaration :: struct {
    using base: Ast_Node;
    identifier: *Ast_Identifier;

    parameters: [..] *Ast_Node;
    body:       *Ast_Block_Statement;

    is_generator: bool;
    is_async:     bool;
}

Ast_Call_Expression :: struct {
    using base: Ast_Node;

    callee:    *Ast_Node;
    arguments: [..] *Ast_Node;
}

Ast_New_Expression :: struct {
    using base: Ast_Node;

    callee:    *Ast_Node;
    arguments: [..] *Ast_Node;
}

Ast_Function_Expression :: struct {
    using base: Ast_Node;

    identifier: *Ast_Identifier;
    parameters: [..] *Ast_Node;
    body:       *Ast_Block_Statement;

    is_generator:           bool;
    is_async:               bool;
    has_home_object:        bool;
    is_derived_constructor: bool;
}

Ast_Arrow_Function_Expression :: struct {
    using base: Ast_Node;

    parameters: [..] *Ast_Node;
    body:       *Ast_Node;

    is_async: bool;
}

Ast_Assignment_Expression :: struct {
    using base: Ast_Node;

    left:  *Ast_Node;
    right: *Ast_Node;

    op: string;
}

Ast_Block_Statement :: struct {
    using base: Ast_Node;

    body: [..] *Ast_Node;
}

Ast_Expression_Statement :: struct {
    using base: Ast_Node;

    expression: *Ast_Node;
}

Ast_Return_Statement :: struct {
    using base: Ast_Node;

    argument: *Ast_Node;
}

Import_Specifier :: struct {
    imported: *Ast_Identifier;
    local:    *Ast_Identifier;
}

Ast_Import_Statement :: struct {
    using base: Ast_Node;

    source:           *Ast_Literal_String;
    specifiers:       [..] Import_Specifier;
    default_import:   *Ast_Identifier;
    namespace_import: *Ast_Identifier;
}

Ast_Import_Expression :: struct {
    using base: Ast_Node;

    argument: *Ast_Node;
}

Export_Specifier :: struct {
    local:    *Ast_Identifier;
    exported: *Ast_Identifier;
}

Ast_Export_Statement :: struct {
    using base: Ast_Node;

    declaration: *Ast_Node;
    is_default:  bool;
    specifiers:  [..] Export_Specifier;
    source:      *Ast_Literal_String;
}

Ast_Try_Statement :: struct {
    using base: Ast_Node;

    try_block:    *Ast_Block_Statement;
    catch_block:  *Ast_Block_Statement;
    finally_block: *Ast_Block_Statement;

    catch_parameter: *Ast_Identifier;
}

Ast_Switch_Case :: struct {
    using base: Ast_Node;

    test:       *Ast_Node;
    consequent: [..] *Ast_Node;
}

Ast_Switch_Statement :: struct {
    using base: Ast_Node;

    discriminant: *Ast_Node;
    cases:        [..] *Ast_Switch_Case;
}

Ast_Unary_Expression :: struct {
    using base: Ast_Node;

    op:    string;
    right: *Ast_Node;
}

Ast_Yield_Expression :: struct {
    using base: Ast_Node;
    argument: *Ast_Node;
}

Ast_Update_Expression :: struct {
    using base: Ast_Node;
    op:      string;
    argument: *Ast_Node;
    prefix:   bool;
}

Ast_Logical_Expression :: struct {
    using base: Ast_Node;
    left:  *Ast_Node;
    right: *Ast_Node;
    op:    string;
}

Ast_Class_Declaration :: struct {
    using base: Ast_Node;

    identifier:  *Ast_Node;
    super_class: *Ast_Node;
    body: *Ast_Class_Body;
}

Ast_Class_Expression :: struct {
    using base: Ast_Node;

    identifier:  *Ast_Node;
    super_class: *Ast_Node;
    body:        *Ast_Class_Body;
}

Ast_Class_Body :: struct {
    using base: Ast_Node;

    body: [..] *Ast_Method_Definition;
}

Ast_Method_Kind :: enum {
    CONSTRUCTOR;
    METHOD;
    GET;
    SET;
}

Ast_Method_Definition :: struct {
    using base: Ast_Node;

    key:   *Ast_Node;
    value: *Ast_Node;

    method_kind: Ast_Method_Kind;

    is_static: bool;
    computed:  bool;
}

Ast_Super_Expression :: struct {
    using base: Ast_Node;
}

#scope_module

decode_utf8_character :: (source_string: string, index: int) -> code_point: u32, length: int {
    if index >= source_string.count return 0, 0;
    byte_0 := source_string[index];
    if byte_0 < 0x80 {
        return cast(u32) byte_0, 1;
    } else if (byte_0 & 0xE0) == 0xC0 {
        if index + 1 >= source_string.count return 0, 1;
        byte_1 := source_string[index + 1];
        byte_0_32: u32 = byte_0 & 0x1F;
        byte_1_32: u32 = byte_1 & 0x3F;
        code_point := (byte_0_32 << 6) | byte_1_32;
        return code_point, 2;
    } else if (byte_0 & 0xF0) == 0xE0 {
        if index + 2 >= source_string.count return 0, 1;
        byte_1 := source_string[index + 1];
        byte_2 := source_string[index + 2];
        byte_0_32: u32 = byte_0 & 0x0F;
        byte_1_32: u32 = byte_1 & 0x3F;
        byte_2_32: u32 = byte_2 & 0x3F;
        code_point := (byte_0_32 << 12) | (byte_1_32 << 6) | byte_2_32;
        return code_point, 3;
    } else if (byte_0 & 0xF8) == 0xF0 {
        if index + 3 >= source_string.count return 0, 1;
        byte_1 := source_string[index + 1];
        byte_2 := source_string[index + 2];
        byte_3 := source_string[index + 3];
        byte_0_32: u32 = byte_0 & 0x07;
        byte_1_32: u32 = byte_1 & 0x3F;
        byte_2_32: u32 = byte_2 & 0x3F;
        byte_3_32: u32 = byte_3 & 0x3F;
        code_point := (byte_0_32 << 18) | (byte_1_32 << 12) | (byte_2_32 << 6) | byte_3_32;
        return code_point, 4;
    }
    return 0, 1;
}

is_ecma_whitespace_or_line_terminator :: (code_point: u32) -> bool {
    if code_point == 0x0009 || code_point == 0x000A || code_point == 0x000B || code_point == 0x000C || code_point == 0x000D || code_point == 0x0020 {
        return true;
    }
    if code_point == 0x00A0 || code_point == 0x1680 || code_point == 0x2028 || code_point == 0x2029 || code_point == 0x202F || code_point == 0x205F || code_point == 0x3000 || code_point == 0xFEFF {
        return true;
    }
    if code_point >= 0x2000 && code_point <= 0x200A {
        return true;
    }
    return false;
}

trim_ecma_whitespace :: (source_string: string) -> string {
    start_index := 0;
    while start_index < source_string.count {
        code_point, character_length := decode_utf8_character(source_string, start_index);
        if is_ecma_whitespace_or_line_terminator(code_point) {
            start_index += character_length;
        } else {
            break;
        }
    }

    last_non_whitespace_index := start_index;
    index := start_index;
    while index < source_string.count {
        code_point, character_length := decode_utf8_character(source_string, index);
        if !is_ecma_whitespace_or_line_terminator(code_point) {
            last_non_whitespace_index = index + character_length;
        }
        index += character_length;
    }

    if start_index >= last_non_whitespace_index return "";
    return slice(source_string, start_index, last_non_whitespace_index - start_index);
}

trim_left_ecma_whitespace :: (source_string: string) -> string {
    start_index := 0;
    while start_index < source_string.count {
        code_point, character_length := decode_utf8_character(source_string, start_index);
        if is_ecma_whitespace_or_line_terminator(code_point) {
            start_index += character_length;
        } else {
            break;
        }
    }
    if start_index >= source_string.count return "";
    return slice(source_string, start_index, source_string.count - start_index);
}

trim_right_ecma_whitespace :: (source_string: string) -> string {
    last_non_whitespace_index := 0;
    index := 0;
    while index < source_string.count {
        code_point, character_length := decode_utf8_character(source_string, index);
        if !is_ecma_whitespace_or_line_terminator(code_point) {
            last_non_whitespace_index = index + character_length;
        }
        index += character_length;
    }
    if last_non_whitespace_index == 0 return "";
    return slice(source_string, 0, last_non_whitespace_index);
}

parse_number_literal :: (text: string) -> float64 {
    trimmed_text := trim_ecma_whitespace(text);
    if !trimmed_text return 0.0;
    if trimmed_text == "Infinity" || trimmed_text == "+Infinity" return positive_infinity_value;
    if trimmed_text == "-Infinity" return negative_infinity_value;

    if starts_with(trimmed_text, "0x") || starts_with(trimmed_text, "0X") {
        value: u64 = 0;
        if trimmed_text.count <= 2 return not_a_number_value;
        for index: 2..trimmed_text.count-1 {
            character := trimmed_text[index];
            digit: u64 = 0;
            if character >= #char "0" && character <= #char "9" digit = cast(u64) (character - #char "0");
            else if character >= #char "a" && character <= #char "f" digit = cast(u64) (character - #char "a" + 10);
            else if character >= #char "A" && character <= #char "F" digit = cast(u64) (character - #char "A" + 10);
            else return not_a_number_value;
            value = (value << 4) | digit;
        }
        return cast(float64) value;
    } else if starts_with(trimmed_text, "0b") || starts_with(trimmed_text, "0B") {
        value: u64 = 0;
        if trimmed_text.count <= 2 return not_a_number_value;
        for index: 2..trimmed_text.count-1 {
            character := trimmed_text[index];
            if character == #char "0" || character == #char "1" {
                value = (value << 1) | cast(u64) (character - #char "0");
            } else return not_a_number_value;
        }
        return cast(float64) value;
    } else if starts_with(trimmed_text, "0o") || starts_with(trimmed_text, "0O") {
        value: u64 = 0;
        if trimmed_text.count <= 2 return not_a_number_value;
        for index: 2..trimmed_text.count-1 {
            character := trimmed_text[index];
            if character >= #char "0" && character <= #char "7" {
                value = (value << 3) | cast(u64) (character - #char "0");
            } else return not_a_number_value;
        }
        return cast(float64) value;
    }
    result, success, remainder_string := string_to_float64(trimmed_text);
    if !success return not_a_number_value;
    if trim_ecma_whitespace(remainder_string).count > 0 return not_a_number_value;
    return result;
}

has_strict_directive :: (statements: [] *Ast_Node) -> bool {
    for statement: statements {
        if !statement break;
        if statement.kind != .EXPRESSION_STATEMENT break;

        expression_statement := cast(*Ast_Expression_Statement) statement;
        if !expression_statement.expression || expression_statement.expression.kind != .LITERAL_STRING break;

        string_literal := cast(*Ast_Literal_String) expression_statement.expression;
        if string_literal.is_parenthesized break;
        if string_literal.raw == "\"use strict\"" || string_literal.raw == "'use strict'" return true;
    }
    return false;
}

#scope_file

has_use_strict_directive :: (tokens: [] Token) -> bool {
    token_index := 0;
    while token_index < tokens.count && (tokens[token_index].type == .WHITESPACE || tokens[token_index].type == .COMMENT) {
        token_index += 1;
    }
    while token_index < tokens.count {
        if tokens[token_index].type != .STRING break;

        string_token := tokens[token_index];
        token_index += 1;
        while token_index < tokens.count && (tokens[token_index].type == .WHITESPACE || tokens[token_index].type == .COMMENT) {
            token_index += 1;
        }

        ends_statement := false;
        if token_index >= tokens.count {
            ends_statement = true;
        } else if tokens[token_index].type == .PUNCTUATION && tokens[token_index].text == ";" {
            ends_statement = true;
            token_index += 1;
        } else if tokens[token_index].type == .PUNCTUATION && tokens[token_index].text == "}" {
            ends_statement = true;
        } else if tokens[token_index].line > string_token.line {
            ends_statement = true;
        }
        if !ends_statement break;

        if string_token.text == "\"use strict\"" || string_token.text == "'use strict'" {
            return true;
        }
        while token_index < tokens.count && (tokens[token_index].type == .WHITESPACE || tokens[token_index].type == .COMMENT) {
            token_index += 1;
        }
    }
    return false;
}

create_identifier :: inline (token: Token) -> *Ast_Identifier {
    identifier := New(Ast_Identifier);
    identifier.kind   = .IDENTIFIER;
    identifier.name   = token.text;
    identifier.line   = token.line;
    identifier.column = token.column;
    return identifier;
}

new_node :: (parser: *Parser, $Node_Type: Type) -> *Node_Type {
    node := New(Node_Type);

    if !is_at_end(parser) {
        token := peek(parser);

        node.line   = token.line;
        node.column = token.column;
    }

    return node;
}

parse_statement :: (parser: *Parser) -> *Ast_Node {
    if is_at_end(parser) return null;

    token := peek(parser);

    if token.type == .WHITESPACE || token.type == .COMMENT {
        skip_whitespace_and_comments(parser);

        if is_at_end(parser) return null;

        token = peek(parser);
    }

    if token.type == .IDENTIFIER {
        old_index := parser.current;
        advance(parser);
        skip_whitespace_and_comments(parser);
        if peek(parser).text == ":" {
            advance(parser);
            skip_whitespace_and_comments(parser);

            node := new_node(parser, Ast_Labeled_Statement);
            node.kind = .LABELED_STATEMENT;
            node.label = token.text;
            node.body = parse_statement(parser);
            return xx node;
        }
        parser.current = old_index;

        if token.text == "let" || token.text == "const" || token.text == "var" {
            return parse_variable_declaration(parser);
        } else if token.text == "function" {
            return xx parse_function_declaration(parser);
        } else if token.text == "async" {
            old_current := parser.current;

            advance(parser);
            skip_whitespace_and_comments(parser);

            next_token := peek(parser);

            if next_token.type == .IDENTIFIER && next_token.text == "function" {
                function_declaration := parse_function_declaration(parser, is_async = true);

                return xx function_declaration;
            }

            parser.current = old_current;
        } else if token.text == "return" {
            return parse_return_statement(parser);
        } else if token.text == "if" {
            return parse_if_statement(parser);
        } else if token.text == "throw" {
            return parse_throw_statement(parser);
        } else if token.text == "while" {
            return parse_while_statement(parser);
        } else if token.text == "do" {
            return parse_do_while_statement(parser);
        } else if token.text == "with" {
            return parse_with_statement(parser);
        } else if token.text == "for" {
            return parse_for_statement(parser);
        } else if token.text == "import" {
            old_current := parser.current;

            advance(parser);
            skip_whitespace_and_comments(parser);

            if peek(parser).text == "(" {
                parser.current = old_current;
            } else {
                if !parser.allow_module_declarations {
                    report_parse_error(parser, token, "Cannot use import statement outside a module");
                    return null;
                }
                parser.current = old_current;
                return xx parse_import_statement(parser);
            }
        } else if token.text == "export" {
            if !parser.allow_module_declarations {
                report_parse_error(parser, token, "Unexpected token 'export'");
                return null;
            }
            return xx parse_export_statement(parser);
        } else if token.text == "try" {
            return xx parse_try_statement(parser);
        } else if token.text == "switch" {
            return xx parse_switch_statement(parser);
        } else if token.text == "break" {
            node := new_node(parser, Ast_Break_Statement);
            node.kind = .BREAK_STATEMENT;

            advance(parser);
            skip_whitespace_and_comments(parser);

            next_token := peek(parser);
            if next_token.type == .IDENTIFIER && next_token.line == token.line {
                node.label = next_token.text;
                advance(parser);
                skip_whitespace_and_comments(parser);
            }

            consume_semicolon(parser);

            return xx node;
        } else if token.text == "continue" {
            node := new_node(parser, Ast_Continue_Statement);
            node.kind = .CONTINUE_STATEMENT;

            advance(parser);
            skip_whitespace_and_comments(parser);

            next_token := peek(parser);
            if next_token.type == .IDENTIFIER && next_token.line == token.line {
                node.label = next_token.text;
                advance(parser);
                skip_whitespace_and_comments(parser);
            }

            consume_semicolon(parser);

            return xx node;
        } else if token.text == "class" {
            return xx parse_class_declaration(parser);
        }
    }

    if token.type == .PUNCTUATION && token.text == "{" {
        return xx parse_block_statement(parser);
    }

    if token.type == .PUNCTUATION && token.text == ";" {
        empty_node := new_node(parser, Ast_Node);
        empty_node.kind = .EMPTY_STATEMENT;
        advance(parser);
        return empty_node;
    }

    return parse_expression_statement(parser);
}

parse_try_statement :: (parser: *Parser) -> *Ast_Try_Statement {
    node := new_node(parser, Ast_Try_Statement);
    node.kind = .TRY_STATEMENT;

    consume(parser, "try");
    skip_whitespace_and_comments(parser);

    node.try_block = parse_block_statement(parser);

    skip_whitespace_and_comments(parser);

    if match(parser, "catch") {
        skip_whitespace_and_comments(parser);

        if match(parser, "(") {
            skip_whitespace_and_comments(parser);

            identifier_token := consume(parser, .IDENTIFIER);
            identifier := create_identifier(identifier_token);

            node.catch_parameter = identifier;

            skip_whitespace_and_comments(parser);
            consume(parser, ")");
        }

        skip_whitespace_and_comments(parser);

        node.catch_block = parse_block_statement(parser);
    }

    skip_whitespace_and_comments(parser);

    if match(parser, "finally") {
        skip_whitespace_and_comments(parser);
        node.finally_block = parse_block_statement(parser);
    }

    return node;
}

parse_switch_statement :: (parser: *Parser) -> *Ast_Switch_Statement {
    node := new_node(parser, Ast_Switch_Statement);
    node.kind = .SWITCH_STATEMENT;

    consume(parser, "switch");
    skip_whitespace_and_comments(parser);
    consume(parser, "(");

    node.discriminant = parse_expression(parser);

    consume(parser, ")");

    skip_whitespace_and_comments(parser);
    consume(parser, "{");

    while !is_at_end(parser) && !check(parser, "}") {
        skip_whitespace_and_comments(parser);

        case_node := new_node(parser, Ast_Switch_Case);
        case_node.kind = .CASE_CLAUSE;

        if match(parser, "case") {
            skip_whitespace_and_comments(parser);

            case_node.test = parse_expression(parser);

            consume(parser, ":");
        } else if match(parser, "default") {
            skip_whitespace_and_comments(parser);
            consume(parser, ":");
        } else {
            report_parse_error(parser, peek(parser), "Expected 'case' or 'default' in switch statement");
            return null;
        }

        while !is_at_end(parser) && !check(parser, "case") && !check(parser, "default") && !check(parser, "}") {
            skip_whitespace_and_comments(parser);
            if is_at_end(parser) || check(parser, "case") || check(parser, "default") || check(parser, "}") break;

            statement := parse_statement(parser);

            if statement array_add(*case_node.consequent, statement);

            skip_whitespace_and_comments(parser);
        }

        array_add(*node.cases, case_node);
    }

    consume(parser, "}");

    return node;
}

parse_block_statement :: (parser: *Parser, is_function_body := false) -> *Ast_Block_Statement {
    node := new_node(parser, Ast_Block_Statement);
    node.kind = .BLOCK_STATEMENT;

    consume(parser, "{");

    old_is_strict := parser.is_strict;
    if is_function_body && !parser.is_strict && parser.current < parser.tokens.count {
        remaining_tokens := array_view(parser.tokens, parser.current, parser.tokens.count - parser.current);
        if has_use_strict_directive(remaining_tokens) {
            parser.is_strict = true;
        }
    }
    defer parser.is_strict = old_is_strict;

    old_in_function_body := parser.in_function_body;
    if is_function_body parser.in_function_body = true;
    defer parser.in_function_body = old_in_function_body;

    while !is_at_end(parser) {
        skip_whitespace_and_comments(parser);
        if check(parser, "}") break;
        if parser.has_error break;

        statement := parse_statement(parser);

        if statement array_add(*node.body, statement);
    }

    consume(parser, "}");

    return node;
}

parse_if_statement :: (parser: *Parser) -> *Ast_Node {
    node := new_node(parser, Ast_If_Statement);
    node.kind = .IF_STATEMENT;

    advance(parser);

    skip_whitespace_and_comments(parser);
    consume(parser, "(");

    node.condition = parse_expression(parser);

    consume(parser, ")");

    skip_whitespace_and_comments(parser);

    if is_at_end(parser) {
        report_parse_error(parser, Token.{ line = node.line, column = node.column }, "Unexpected end of input");
        return null;
    }

    node.then_branch = parse_statement(parser);

    skip_whitespace_and_comments(parser);

    if match(parser, "else") {
        skip_whitespace_and_comments(parser);
        if is_at_end(parser) {
            report_parse_error(parser, Token.{ line = node.line, column = node.column }, "Unexpected end of input");
            return null;
        }
        node.else_branch = parse_statement(parser);
    }

    return xx node;
}

parse_while_statement :: (parser: *Parser) -> *Ast_Node {
    node := new_node(parser, Ast_While_Statement);
    node.kind = .WHILE_STATEMENT;

    advance(parser);

    skip_whitespace_and_comments(parser);
    consume(parser, "(");

    node.condition = parse_expression(parser);

    consume(parser, ")");

    skip_whitespace_and_comments(parser);

    if is_at_end(parser) {
        report_parse_error(parser, Token.{ line = node.line, column = node.column }, "Unexpected end of input");
        return null;
    }

    node.body = parse_statement(parser);

    return xx node;
}

parse_do_while_statement :: (parser: *Parser) -> *Ast_Node {
    node := new_node(parser, Ast_Do_While_Statement);
    node.kind = .DO_WHILE_STATEMENT;

    advance(parser); // consume 'do'

    skip_whitespace_and_comments(parser);
    node.body = parse_statement(parser);

    skip_whitespace_and_comments(parser);
    consume(parser, "while");

    skip_whitespace_and_comments(parser);
    consume(parser, "(");

    node.condition = parse_expression(parser);

    consume(parser, ")");

    skip_whitespace_and_comments(parser);
    match(parser, ";"); // Optional semicolon or ASI

    return xx node;
}

parse_with_statement :: (parser: *Parser) -> *Ast_Node {
    if parser.is_strict {
        token := peek(parser);
        report_parse_error(parser, token, "Strict mode code may not include a with statement");
        return null;
    }

    node := new_node(parser, Ast_With_Statement);
    node.kind = .WITH_STATEMENT;

    advance(parser); // consume 'with'

    skip_whitespace_and_comments(parser);
    consume(parser, "(");

    skip_whitespace_and_comments(parser);
    node.object = parse_expression(parser);

    skip_whitespace_and_comments(parser);
    consume(parser, ")");

    skip_whitespace_and_comments(parser);
    if is_at_end(parser) {
        report_parse_error(parser, Token.{ line = node.line, column = node.column }, "Unexpected end of input");
        return null;
    }
    node.body = parse_statement(parser);

    return xx node;
}

parse_for_statement :: (parser: *Parser) -> *Ast_Node {
    start_token := peek(parser);

    advance(parser);

    skip_whitespace_and_comments(parser);
    consume(parser, "(");

    old_current := parser.current;

    skip_whitespace_and_comments(parser);

    is_for_of := false;
    is_for_in := false;
    token     := peek(parser);

    if token.type == .IDENTIFIER && (token.text == "let" || token.text == "const" || token.text == "var") {
        advance(parser);
        skip_whitespace_and_comments(parser);

        next_token := peek(parser);

        if next_token.type == .IDENTIFIER || (next_token.type == .PUNCTUATION && (next_token.text == "[" || next_token.text == "{")) {
            if next_token.type == .IDENTIFIER {
                advance(parser);
            } else {
                depth := 0;

                while !is_at_end(parser) {
                    advance_token := advance(parser);

                    if      advance_token.text == "[" || advance_token.text == "{" depth += 1;
                    else if advance_token.text == "]" || advance_token.text == "}" depth -= 1;

                    if depth == 0 break;
                }
            }

            skip_whitespace_and_comments(parser);

            if peek(parser).type == .IDENTIFIER && peek(parser).text == "of" {
                is_for_of = true;
            } else if peek(parser).type == .IDENTIFIER && peek(parser).text == "in" {
                is_for_in = true;
            }
        }
    } else if token.type == .IDENTIFIER || (token.type == .PUNCTUATION && (token.text == "[" || token.text == "{")) {
        if token.type == .IDENTIFIER {
            advance(parser);
        } else {
            depth := 0;

            while !is_at_end(parser) {
                advance_token := advance(parser);

                if      advance_token.text == "[" || advance_token.text == "{" depth += 1;
                else if advance_token.text == "]" || advance_token.text == "}" depth -= 1;

                if depth == 0 break;
            }
        }

        skip_whitespace_and_comments(parser);

        if peek(parser).type == .IDENTIFIER && peek(parser).text == "of" {
            is_for_of = true;
        } else if peek(parser).type == .IDENTIFIER && peek(parser).text == "in" {
            is_for_in = true;
        }
    }

    parser.current = old_current;

    if is_for_of || is_for_in {
        node_kind := ifx is_for_of then Ast_Kind.FOR_OF_STATEMENT else Ast_Kind.FOR_IN_STATEMENT;

        node: *Ast_Node;
        if is_for_of {
            node = xx new_node(parser, Ast_For_Of_Statement);
        } else {
            node = xx new_node(parser, Ast_For_In_Statement);
        }

        node.kind = node_kind;
        node.line = start_token.line;
        node.column = start_token.column;

        skip_whitespace_and_comments(parser);

        token = peek(parser);

        old_allow_in := parser.allow_in;
        parser.allow_in = false;

        if token.type == .IDENTIFIER && (token.text == "let" || token.text == "const" || token.text == "var") {
            declaration := new_node(parser, Ast_Variable_Declaration);
            declaration.kind = .VARIABLE_DECLARATION;
            declaration.declaration_type = advance(parser).text;

            skip_whitespace_and_comments(parser);

            next_token := peek(parser);

            declarator := new_node(parser, Ast_Variable_Declarator);
            declarator.kind = .VARIABLE_DECLARATOR;

            if next_token.type == .PUNCTUATION && (next_token.text == "[" || next_token.text == "{") {
                declarator.identifier = parse_primary(parser);
            } else {
                identifier_token := consume(parser, .IDENTIFIER);
                identifier := create_identifier(identifier_token);

                declarator.identifier = xx identifier;
            }
            array_add(*declaration.declarations, declarator);

            if is_for_of {
                (cast(*Ast_For_Of_Statement) node).left = xx declaration;
            } else {
                (cast(*Ast_For_In_Statement) node).left = xx declaration;
            }
        } else {
            left_expression := parse_expression(parser);
            if is_for_of {
                (cast(*Ast_For_Of_Statement) node).left = left_expression;
            } else {
                (cast(*Ast_For_In_Statement) node).left = left_expression;
            }
        }

        parser.allow_in = old_allow_in;

        skip_whitespace_and_comments(parser);
        if is_for_of consume(parser, "of");
        else         consume(parser, "in");

        right_expression := parse_expression(parser);
        if is_for_of {
            (cast(*Ast_For_Of_Statement) node).right = right_expression;
        } else {
            (cast(*Ast_For_In_Statement) node).right = right_expression;
        }

        consume(parser, ")");

        skip_whitespace_and_comments(parser);

        if is_at_end(parser) {
            report_parse_error(parser, start_token, "Unexpected end of input");
            return null;
        }

        body_expression := parse_statement(parser);
        if !body_expression && !parser.has_error {
            report_parse_error(parser, start_token, "Unexpected end of input");
            return null;
        }
        if is_for_of {
            (cast(*Ast_For_Of_Statement) node).body = body_expression;
        } else {
            (cast(*Ast_For_In_Statement) node).body = body_expression;
        }

        return xx node;
    }

    node := new_node(parser, Ast_For_Statement);

    node.kind   = .FOR_STATEMENT;
    node.line   = start_token.line;
    node.column = start_token.column;

    skip_whitespace_and_comments(parser);

    if !check(parser, ";") {
        old_allow_in := parser.allow_in;
        parser.allow_in = false;

        token := peek(parser);

        if token.type == .IDENTIFIER && (token.text == "let" || token.text == "const" || token.text == "var") {
            node.init = parse_variable_declaration(parser);
        } else {
            node.init = parse_expression_statement(parser);
        }

        parser.allow_in = old_allow_in;
    } else {
        consume(parser, ";");
    }

    skip_whitespace_and_comments(parser);

    if !check(parser, ";") {
        node.condition = parse_expression(parser);
    }

    consume(parser, ";");

    skip_whitespace_and_comments(parser);

    if !check(parser, ")") {
        node.update = parse_expression(parser);
    }

    consume(parser, ")");

    skip_whitespace_and_comments(parser);

    if is_at_end(parser) {
        report_parse_error(parser, start_token, "Unexpected end of input");
        return null;
    }

    node.body = parse_statement(parser);
    if !node.body && !parser.has_error {
        report_parse_error(parser, start_token, "Unexpected end of input");
        return null;
    }

    return xx node;
}

parse_variable_declaration :: (parser: *Parser) -> *Ast_Node {
    variable_declaration := new_node(parser, Ast_Variable_Declaration);
    variable_declaration.kind = .VARIABLE_DECLARATION;

    type_token := advance(parser);
    variable_declaration.declaration_type = type_token.text;

    skip_whitespace_and_comments(parser);

    while true {
        if parser.has_error break;
        declarator := new_node(parser, Ast_Variable_Declarator);
        declarator.kind = .VARIABLE_DECLARATOR;

        token := peek(parser);

        if token.type == .PUNCTUATION && (token.text == "[" || token.text == "{") {
            declarator.identifier = parse_primary(parser);
        } else {
            identifier_token := consume(parser, .IDENTIFIER);
            if parser.is_strict && is_strict_future_reserved_word(identifier_token.text) {
                report_parse_error(parser, identifier_token, tprint("SyntaxError: Reserved word '%' cannot be used as an identifier in strict mode", identifier_token.text));
            } else if parser.is_strict && (identifier_token.text == "eval" || identifier_token.text == "arguments") {
                report_parse_error(parser, identifier_token, tprint("SyntaxError: '%' cannot be used as a variable name in strict mode", identifier_token.text));
            } else if is_reserved_word(identifier_token.text) {
                report_parse_error(parser, identifier_token, tprint("SyntaxError: Reserved word '%' cannot be used as an identifier", identifier_token.text));
            }
            identifier := create_identifier(identifier_token);

            declarator.identifier = xx identifier;
        }

        skip_whitespace_and_comments(parser);

        if match(parser, "=") {
            skip_whitespace_and_comments(parser);
            declarator.init = parse_expression(parser);
        }

        array_add(*variable_declaration.declarations, declarator);

        skip_whitespace_and_comments(parser);
        if !match(parser, ",") {
            break;
        }
        skip_whitespace_and_comments(parser);
    }

    consume_semicolon(parser);

    return xx variable_declaration;
}

parse_parameter_item :: (parser: *Parser) -> *Ast_Node {
    skip_whitespace_and_comments(parser);
    if check(parser, "...") {
        advance(parser);
        spread_element := new_node(parser, Ast_Spread_Element);
        spread_element.kind = .SPREAD_ELEMENT;
        skip_whitespace_and_comments(parser);
        token := peek(parser);
        if token.type == .PUNCTUATION && (token.text == "[" || token.text == "{") {
            spread_element.argument = parse_primary(parser);
        } else {
            parameter_token := consume(parser, .IDENTIFIER);
            if parser.is_strict && is_strict_future_reserved_word(parameter_token.text) {
                report_parse_error(parser, parameter_token, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name in strict mode", parameter_token.text));
            } else if parser.is_strict && (parameter_token.text == "eval" || parameter_token.text == "arguments") {
                report_parse_error(parser, parameter_token, tprint("SyntaxError: Parameter name '%' is not allowed in strict mode", parameter_token.text));
            } else if is_reserved_word(parameter_token.text) {
                report_parse_error(parser, parameter_token, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name", parameter_token.text));
            }
            parameter := create_identifier(parameter_token);
            spread_element.argument = xx parameter;
        }
        return xx spread_element;
    }

    target_node: *Ast_Node;
    token := peek(parser);
    if token.type == .PUNCTUATION && (token.text == "[" || token.text == "{") {
        target_node = parse_primary(parser);
    } else {
        parameter_token := consume(parser, .IDENTIFIER);
        if parser.is_strict && is_strict_future_reserved_word(parameter_token.text) {
            report_parse_error(parser, parameter_token, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name in strict mode", parameter_token.text));
        } else if parser.is_strict && (parameter_token.text == "eval" || parameter_token.text == "arguments") {
            report_parse_error(parser, parameter_token, tprint("SyntaxError: Parameter name '%' is not allowed in strict mode", parameter_token.text));
        } else if is_reserved_word(parameter_token.text) {
            report_parse_error(parser, parameter_token, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name", parameter_token.text));
        }
        parameter := create_identifier(parameter_token);
        target_node = xx parameter;
    }

    skip_whitespace_and_comments(parser);
    if match(parser, "=") {
        skip_whitespace_and_comments(parser);
        initializer := parse_assignment(parser);
        assignment_expression := new_node(parser, Ast_Assignment_Expression);
        assignment_expression.kind = .ASSIGNMENT_EXPRESSION;
        assignment_expression.left = target_node;
        assignment_expression.right = initializer;
        assignment_expression.op = "=";
        return xx assignment_expression;
    }

    return target_node;
}

parse_function_declaration :: (parser: *Parser, is_async: bool = false) -> *Ast_Function_Declaration {
    old_allow_new_target := parser.allow_new_target;
    old_allow_super_property := parser.allow_super_property;
    old_allow_super_call := parser.allow_super_call;
    parser.allow_new_target = true;
    parser.allow_super_property = false;
    parser.allow_super_call = false;
    defer {
        parser.allow_new_target = old_allow_new_target;
        parser.allow_super_property = old_allow_super_property;
        parser.allow_super_call = old_allow_super_call;
    }

    function_declaration := new_node(parser, Ast_Function_Declaration);
    function_declaration.kind = .FUNCTION_DECLARATION;
    function_declaration.is_async = is_async;

    consume(parser, .IDENTIFIER);

    skip_whitespace_and_comments(parser);

    if match(parser, "*") {
        function_declaration.is_generator = true;
        skip_whitespace_and_comments(parser);
    }

    identifier_token := consume(parser, .IDENTIFIER);
    if parser.is_strict && is_strict_future_reserved_word(identifier_token.text) {
        report_parse_error(parser, identifier_token, tprint("SyntaxError: Reserved word '%' cannot be used as a function name in strict mode", identifier_token.text));
    } else if parser.is_strict && (identifier_token.text == "eval" || identifier_token.text == "arguments") {
        report_parse_error(parser, identifier_token, tprint("SyntaxError: '%' cannot be used as a function name in strict mode", identifier_token.text));
    } else if is_reserved_word(identifier_token.text) {
        report_parse_error(parser, identifier_token, tprint("SyntaxError: Reserved word '%' cannot be used as a function name", identifier_token.text));
    }
    identifier := create_identifier(identifier_token);

    function_declaration.identifier = identifier;

    skip_whitespace_and_comments(parser);

    consume(parser, "(");

    if !check(parser, ")") {
        while true {
            if parser.has_error break;
            parameter := parse_parameter_item(parser);
            array_add(*function_declaration.parameters, parameter);
            if parameter.kind == .SPREAD_ELEMENT break;

            skip_whitespace_and_comments(parser);
            if !match(parser, ",") break;
            skip_whitespace_and_comments(parser);
            if check(parser, ")") break;
        }
    }

    skip_whitespace_and_comments(parser);
    consume(parser, ")");

    skip_whitespace_and_comments(parser);

    function_declaration.body = parse_block_statement(parser, is_function_body = true);
    validate_function_parameters(parser, function_declaration.parameters, xx function_declaration.body, function_declaration.is_async, function_declaration.is_generator);

    return function_declaration;
}

node_contains_await :: (node: *Ast_Node) -> bool {
    if !node return false;
    if node.kind == .AWAIT_EXPRESSION return true;

    if node.kind == .ASSIGNMENT_EXPRESSION {
        assignment := cast(*Ast_Assignment_Expression) node;
        return node_contains_await(assignment.left) || node_contains_await(assignment.right);
    }
    if node.kind == .BINARY_EXPRESSION {
        binary_expression := cast(*Ast_Binary_Expression) node;
        return node_contains_await(binary_expression.left) || node_contains_await(binary_expression.right);
    }
    if node.kind == .UNARY_EXPRESSION {
        unary_expression := cast(*Ast_Unary_Expression) node;
        return node_contains_await(unary_expression.right);
    }
    if node.kind == .YIELD_EXPRESSION {
        yield_expression := cast(*Ast_Yield_Expression) node;
        return node_contains_await(yield_expression.argument);
    }
    if node.kind == .CALL_EXPRESSION {
        call_expression := cast(*Ast_Call_Expression) node;
        if node_contains_await(call_expression.callee) return true;
        for call_expression.arguments if node_contains_await(it) return true;
    }
    if node.kind == .SPREAD_ELEMENT {
        spread_element := cast(*Ast_Spread_Element) node;
        return node_contains_await(spread_element.argument);
    }
    if node.kind == .ARRAY_LITERAL {
        array_literal := cast(*Ast_Array_Literal) node;
        for array_literal.elements if node_contains_await(it) return true;
    }
    if node.kind == .OBJECT_LITERAL {
        object_literal := cast(*Ast_Object_Literal) node;
        for object_literal.properties {
            if node_contains_await(it.key_expression) || node_contains_await(it.value) return true;
        }
    }
    return false;
}

node_contains_yield :: (node: *Ast_Node) -> bool {
    if !node return false;
    if node.kind == .YIELD_EXPRESSION return true;

    if node.kind == .ASSIGNMENT_EXPRESSION {
        assignment := cast(*Ast_Assignment_Expression) node;
        return node_contains_yield(assignment.left) || node_contains_yield(assignment.right);
    }
    if node.kind == .BINARY_EXPRESSION {
        binary_expression := cast(*Ast_Binary_Expression) node;
        return node_contains_yield(binary_expression.left) || node_contains_yield(binary_expression.right);
    }
    if node.kind == .UNARY_EXPRESSION {
        unary_expression := cast(*Ast_Unary_Expression) node;
        return node_contains_yield(unary_expression.right);
    }
    if node.kind == .AWAIT_EXPRESSION {
        yield_expression := cast(*Ast_Yield_Expression) node;
        return node_contains_yield(yield_expression.argument);
    }
    if node.kind == .CALL_EXPRESSION {
        call_expression := cast(*Ast_Call_Expression) node;
        if node_contains_yield(call_expression.callee) return true;
        for call_expression.arguments if node_contains_yield(it) return true;
    }
    if node.kind == .SPREAD_ELEMENT {
        spread_element := cast(*Ast_Spread_Element) node;
        return node_contains_yield(spread_element.argument);
    }
    if node.kind == .ARRAY_LITERAL {
        array_literal := cast(*Ast_Array_Literal) node;
        for array_literal.elements if node_contains_yield(it) return true;
    }
    if node.kind == .OBJECT_LITERAL {
        object_literal := cast(*Ast_Object_Literal) node;
        for object_literal.properties {
            if node_contains_yield(it.key_expression) || node_contains_yield(it.value) return true;
        }
    }
    return false;
}

is_reserved_word :: (name: string) -> bool {
    if name == {
        case "null";       return true;
        case "true";       return true;
        case "false";      return true;
        case "break";      return true;
        case "case";       return true;
        case "catch";      return true;
        case "class";      return true;
        case "const";      return true;
        case "continue";   return true;
        case "debugger";   return true;
        case "default";    return true;
        case "delete";     return true;
        case "do";         return true;
        case "else";       return true;
        case "export";     return true;
        case "extends";    return true;
        case "finally";    return true;
        case "for";        return true;
        case "function";   return true;
        case "if";         return true;
        case "import";     return true;
        case "in";         return true;
        case "instanceof"; return true;
        case "new";        return true;
        case "return";     return true;
        case "super";      return true;
        case "switch";     return true;
        case "this";       return true;
        case "throw";      return true;
        case "try";        return true;
        case "typeof";     return true;
        case "var";        return true;
        case "void";       return true;
        case "while";      return true;
        case "with";       return true;
        case "yield";      return true;
        case "await";      return true;
    }
    return false;
}

is_strict_future_reserved_word :: (name: string) -> bool {
    if name == {
        case "implements"; return true;
        case "interface";  return true;
        case "let";        return true;
        case "package";    return true;
        case "private";    return true;
        case "protected";  return true;
        case "public";     return true;
        case "static";     return true;
        case "yield";      return true;
    }
    return false;
}

validate_function_parameters :: (parser: *Parser, parameters: [] *Ast_Node, body: *Ast_Node, is_async: bool = false, is_generator: bool = false) {
    for parameter: parameters {
        if !parameter continue;
        parameter_name := "";

        if parameter.kind == .IDENTIFIER {
            parameter_name = (cast(*Ast_Identifier) parameter).name;
        } else if parameter.kind == .SPREAD_ELEMENT {
            spread_element := cast(*Ast_Spread_Element) parameter;
            if spread_element.argument && spread_element.argument.kind == .IDENTIFIER {
                parameter_name = (cast(*Ast_Identifier) spread_element.argument).name;
            }
        } else if parameter.kind == .ASSIGNMENT_EXPRESSION {
            assignment_pattern := cast(*Ast_Assignment_Expression) parameter;
            if assignment_pattern.left && assignment_pattern.left.kind == .IDENTIFIER {
                parameter_name = (cast(*Ast_Identifier) assignment_pattern.left).name;
            }
        }

        if parameter_name.count > 0 && is_reserved_word(parameter_name) {
            token := Token.{ line = parameter.line, column = parameter.column, text = parameter_name };
            report_parse_error(parser, token, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name", parameter_name));
            return;
        }
    }

    if is_async {
        for parameter: parameters {
            if node_contains_await(parameter) {
                token := Token.{ line = parameter.line, column = parameter.column, text = "await" };
                report_parse_error(parser, token, "SyntaxError: await expression not allowed in function parameters");
                return;
            }
        }
    }

    if is_generator {
        for parameter: parameters {
            if node_contains_yield(parameter) {
                token := Token.{ line = parameter.line, column = parameter.column, text = "yield" };
                report_parse_error(parser, token, "SyntaxError: yield expression not allowed in function parameters");
                return;
            }
        }
    }

    if !body return;

    is_strict := false;

    if body.kind == .BLOCK_STATEMENT {
        block_statement := cast(*Ast_Block_Statement) body;
        is_strict = has_strict_directive(block_statement.body);
    }

    if is_strict {
        seen_names: Table(string, bool);
        seen_names.allocator = temp;

        for parameter: parameters {
            if !parameter continue;
            parameter_name := "";

            if parameter.kind == .IDENTIFIER {
                parameter_name = (cast(*Ast_Identifier) parameter).name;
            } else if parameter.kind == .SPREAD_ELEMENT {
                spread_element := cast(*Ast_Spread_Element) parameter;
                if spread_element.argument && spread_element.argument.kind == .IDENTIFIER {
                    parameter_name = (cast(*Ast_Identifier) spread_element.argument).name;
                }
            } else if parameter.kind == .ASSIGNMENT_EXPRESSION {
                assignment_pattern := cast(*Ast_Assignment_Expression) parameter;
                if assignment_pattern.left && assignment_pattern.left.kind == .IDENTIFIER {
                    parameter_name = (cast(*Ast_Identifier) assignment_pattern.left).name;
                }
            }

            if parameter_name.count > 0 {
                if parameter_name == "eval" || parameter_name == "arguments" {
                    token := Token.{ line = parameter.line, column = parameter.column, text = parameter_name };
                    report_parse_error(parser, token, tprint("SyntaxError: Parameter name '%' is not allowed in strict mode", parameter_name));
                    return;
                }

                if is_strict_future_reserved_word(parameter_name) {
                    token := Token.{ line = parameter.line, column = parameter.column, text = parameter_name };
                    report_parse_error(parser, token, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name in strict mode", parameter_name));
                    return;
                }

                if table_contains(*seen_names, parameter_name) {
                    token := Token.{ line = parameter.line, column = parameter.column, text = parameter_name };
                    report_parse_error(parser, token, tprint("SyntaxError: Duplicate parameter name '%' not allowed in strict mode", parameter_name));
                    return;
                }
                table_add(*seen_names, parameter_name, true);
            }
        }
    }
}

parse_return_statement :: (parser: *Parser) -> *Ast_Node {
    if !parser.in_function_body {
        report_parse_error(parser, peek(parser), "Illegal return statement");
        return null;
    }

    return_statement := new_node(parser, Ast_Return_Statement);
    return_statement.kind = .RETURN_STATEMENT;

    advance(parser);

    if !can_insert_semicolon(parser) {
        return_statement.argument = parse_expression(parser);
    }

    consume_semicolon(parser);

    return xx return_statement;
}

parse_throw_statement :: (parser: *Parser) -> *Ast_Node {
    node := new_node(parser, Ast_Throw_Statement);
    node.kind = .THROW_STATEMENT;

    advance(parser);

    if !can_insert_semicolon(parser) {
        node.argument = parse_expression(parser);
    }

    consume_semicolon(parser);

    return xx node;
}

parse_expression_statement :: (parser: *Parser) -> *Ast_Node {
    node := new_node(parser, Ast_Expression_Statement);
    node.kind = .EXPRESSION_STATEMENT;

    node.expression = parse_expression(parser);

    consume_semicolon(parser);

    return xx node;
}

parse_expression :: (parser: *Parser) -> *Ast_Node {
    return parse_assignment(parser);
}

parse_assignment :: (parser: *Parser) -> *Ast_Node {
    left := parse_conditional(parser);
    if !left return null;

    skip_whitespace_and_comments(parser);

    if is_at_end(parser) return left;

    token := peek(parser);

    if token.type == .OPERATOR && (token.text == "=" || token.text == "+=" || token.text == "-=" || token.text == "*=" || token.text == "/=" || token.text == "%=" || token.text == "**=" || token.text == "<<=" || token.text == ">>=" || token.text == ">>>=" || token.text == "&=" || token.text == "|=" || token.text == "^=" || token.text == "&&=" || token.text == "||=" || token.text == "??=") {
        advance(parser);

        if parser.is_strict && left.kind == .IDENTIFIER {
            identifier := cast(*Ast_Identifier) left;
            if identifier.name == "eval" || identifier.name == "arguments" {
                report_parse_error(parser, Token.{ line = identifier.line, column = identifier.column, text = identifier.name }, tprint("SyntaxError: Cannot assign to '%' in strict mode", identifier.name));
            }
        }

        node := New(Ast_Assignment_Expression);

        node.kind   = .ASSIGNMENT_EXPRESSION;
        node.left   = left;
        node.line   = left.line;
        node.column = left.column;
        node.op     = token.text;
        node.right  = parse_assignment(parser);

        return xx node;
    }

    return left;
}

parse_conditional :: (parser: *Parser) -> *Ast_Node {
    left := parse_binary(parser, 0);
    if !left return null;

    skip_whitespace_and_comments(parser);

    if match(parser, "?") {
        node := New(Ast_Conditional_Expression);

        node.kind   = .CONDITIONAL_EXPRESSION;
        node.line   = left.line;
        node.column = left.column;
        node.test   = left;

        skip_whitespace_and_comments(parser);

        node.consequent = parse_assignment(parser);

        skip_whitespace_and_comments(parser);
        consume(parser, ":");

        skip_whitespace_and_comments(parser);

        node.alternate = parse_assignment(parser);

        return xx node;
    }

    return left;
}

parse_binary :: (parser: *Parser, precedence: int) -> *Ast_Node {
    left := parse_unary(parser);
    if !left return null;

    while true {
        skip_whitespace_and_comments(parser);

        if is_at_end(parser) break;

        token := peek(parser);
        if token.type != .OPERATOR && !(token.type == .IDENTIFIER && (token.text == "instanceof" || (token.text == "in" && parser.allow_in))) break;

        next_precedence := get_precedence(token.text);
        if next_precedence <= precedence break;

        advance(parser);

        precedence_value := next_precedence;
        if token.text == "**" precedence_value -= 1;

        right := parse_binary(parser, precedence_value);

        if token.text == "&&" || token.text == "||" || token.text == "??" {
            node := New(Ast_Logical_Expression);

            node.kind   = .LOGICAL_EXPRESSION;
            node.left   = left;
            node.line   = left.line;
            node.column = left.column;
            node.right  = right;
            node.op     = token.text;

            left = xx node;
        } else {
            node := New(Ast_Binary_Expression);

            node.kind   = .BINARY_EXPRESSION;
            node.left   = left;
            node.line   = left.line;
            node.column = left.column;
            node.op     = token.text;
            node.right  = right;

            left = xx node;
        }
    }

    return left;
}

parse_unary :: (parser: *Parser) -> *Ast_Node {
    skip_whitespace_and_comments(parser);
    if is_at_end(parser) return null;

    token := peek(parser);
    if (token.type == .OPERATOR && (token.text == "!" || token.text == "-" || token.text == "+" || token.text == "++" || token.text == "--" || token.text == "void" || token.text == "delete")) || (token.type == .IDENTIFIER && (token.text == "typeof" || token.text == "yield" || token.text == "await" || token.text == "void" || token.text == "delete")) {
        advance(parser);

        if token.text == "++" || token.text == "--" {
            argument := parse_unary(parser);
            if !argument {
                report_parse_error(parser, token, tprint("SyntaxError: Unexpected token '%' (PUNCTUATION)", token.text));
                return null;
            }
            node := New(Ast_Update_Expression);

            node.kind     = .UPDATE_EXPRESSION;
            node.line     = token.line;
            node.column   = token.column;
            node.op       = token.text;
            node.prefix   = true;
            node.argument = argument;

            return xx node;
        }

        if token.text == "yield" {
            node := New(Ast_Yield_Expression);

            node.kind   = .YIELD_EXPRESSION;
            node.line   = token.line;
            node.column = token.column;

            skip_whitespace_and_comments(parser);

            if !check(parser, ";") && !check(parser, "}") && !check(parser, ")") && !check(parser, ",") {
                node.argument = parse_expression(parser);
            }

            return xx node;
        }

        if token.text == "await" {
            argument := parse_expression(parser);
            if !argument {
                report_parse_error(parser, token, "SyntaxError: Expected expression after await");
                return null;
            }
            node := New(Ast_Yield_Expression);

            node.kind     = .AWAIT_EXPRESSION;
            node.line     = token.line;
            node.column   = token.column;
            node.argument = argument;

            return xx node;
        }

        right := parse_unary(parser);
        if !right {
            report_parse_error(parser, token, tprint("SyntaxError: Unexpected token '%' (PUNCTUATION)", token.text));
            return null;
        }

        node := New(Ast_Unary_Expression);

        node.kind   = .UNARY_EXPRESSION;
        node.line   = token.line;
        node.column = token.column;
        node.op     = token.text;
        node.right  = right;

        return xx node;
    }

    return parse_postfix(parser);
}

get_precedence :: (operator_string: string) -> int {
    if operator_string == "??"         return 1;
    if operator_string == "||"         return 2;
    if operator_string == "&&"         return 3;
    if operator_string == "|"          return 4;
    if operator_string == "^"          return 5;
    if operator_string == "&"          return 6;
    if operator_string == "=="         return 7;
    if operator_string == "!="         return 7;
    if operator_string == "==="        return 7;
    if operator_string == "!=="        return 7;
    if operator_string == "<"          return 8;
    if operator_string == ">"          return 8;
    if operator_string == "<="         return 8;
    if operator_string == ">="         return 8;
    if operator_string == "in"         return 8;
    if operator_string == "instanceof" return 8;
    if operator_string == "<<"         return 9;
    if operator_string == ">>"         return 9;
    if operator_string == ">>>"        return 9;
    if operator_string == "+"          return 10;
    if operator_string == "-"          return 10;
    if operator_string == "*"          return 11;
    if operator_string == "/"          return 11;
    if operator_string == "%"          return 11;
    if operator_string == "**"         return 12;

    return 0;
}

parse_postfix :: (parser: *Parser, allow_calls: bool = true) -> *Ast_Node {
    left := parse_primary(parser);
    if !left return null;

    while true {
        skip_whitespace_and_comments(parser);

        if is_at_end(parser) break;

        token := peek(parser);

        if allow_calls && token.type == .PUNCTUATION && token.text == "(" {
            if left.kind == .SUPER_EXPRESSION && !parser.allow_super_call {
                report_parse_error(parser, token, "'super' call unexpected here");
                return null;
            }

            advance(parser);

            call := New(Ast_Call_Expression);

            call.kind   = .CALL_EXPRESSION;
            call.line   = left.line;
            call.column = left.column;
            call.callee = left;

            if !check(parser, ")") {
                while true {
                    if parser.has_error break;
                    skip_whitespace_and_comments(parser);

                    if check(parser, "...") {
                        advance(parser);

                        spread_element := new_node(parser, Ast_Spread_Element);

                        spread_element.kind     = .SPREAD_ELEMENT;
                        spread_element.argument = parse_assignment(parser);

                        array_add(*call.arguments, xx spread_element);
                    } else {
                        argument := parse_expression(parser);
                        array_add(*call.arguments, xx argument);
                    }

                    skip_whitespace_and_comments(parser);

                    if !match(parser, ",") break;

                    skip_whitespace_and_comments(parser);
                    if check(parser, ")") break;
                }
            }

            consume(parser, ")");

            left = xx call;
        } else if token.type == .PUNCTUATION && token.text == "." {
            if left.kind == .SUPER_EXPRESSION && !parser.allow_super_property {
                report_parse_error(parser, token, "'super' keyword unexpected here");
                return null;
            }

            advance(parser);

            member := New(Ast_Member_Expression);

            member.kind     = .MEMBER_EXPRESSION;
            member.line     = left.line;
            member.column   = left.column;
            member.object   = left;
            member.computed = false;

            skip_whitespace_and_comments(parser);

            property_token := consume(parser, .IDENTIFIER);
            identifier := create_identifier(property_token);

            member.property = xx identifier;

            left = xx member;
        } else if token.type == .PUNCTUATION && token.text == "[" {
            if left.kind == .SUPER_EXPRESSION && !parser.allow_super_property {
                report_parse_error(parser, token, "'super' keyword unexpected here");
                return null;
            }

            advance(parser);

            member := New(Ast_Member_Expression);

            member.kind     = .MEMBER_EXPRESSION;
            member.line     = left.line;
            member.column   = left.column;
            member.object   = left;
            member.computed = true;

            skip_whitespace_and_comments(parser);

            member.property = parse_expression(parser);

            consume(parser, "]");

            left = xx member;
        } else if token.type == .OPERATOR && (token.text == "++" || token.text == "--") {
            if token.line > parser.last_token_line break;
            advance(parser);

            node := New(Ast_Update_Expression);

            node.kind     = .UPDATE_EXPRESSION;
            node.line     = token.line;
            node.column   = token.column;
            node.op       = token.text;
            node.prefix   = false;
            node.argument = left;

            left = xx node;
        } else {
            break;
        }
    }

    if left.kind == .SUPER_EXPRESSION {
        report_parse_error(parser, Token.{ line = left.line, column = left.column }, "'super' keyword unexpected here");
        return null;
    }

    return left;
}

parse_primary :: (parser: *Parser) -> *Ast_Node {
    skip_whitespace_and_comments(parser);

    token := peek(parser);

    if token.type == .NUMBER {
        advance(parser);

        clean_text := strip_underscores(token.text);

        if ends_with(token.text, "n") || ends_with(token.text, "N") {
            node := New(Ast_Literal_BigInt);
            node.kind   = .LITERAL_BIGINT;
            node.line   = token.line;
            node.column = token.column;
            slice_text := clean_text;
            slice_text.count -= 1;
            _, _, valid := parse_string_to_big_int_limbs(slice_text, allow_sign = false);
            if !valid {
                report_parse_error(parser, token, "Invalid BigInt literal");
                return null;
            }
            node.digits_text = slice_text;
            node.text        = token.text;
            return xx node;
        }

        node := New(Ast_Literal_Number);

        node.kind   = .LITERAL_NUMBER;
        node.line   = token.line;
        node.column = token.column;
        node.value  = parse_number_literal(clean_text);
        node.text   = token.text;

        return xx node;
    }

    if token.type == .STRING {
        advance(parser);

        node := New(Ast_Literal_String);

        node.kind   = .LITERAL_STRING;
        node.line   = token.line;
        node.column = token.column;
        node.value  = unescape_string(slice(token.text, 1, token.text.count - 2));
        node.raw    = token.text;

        return xx node;
    }

    if token.type == .REGEXP {
        advance(parser);

        node := new_node(parser, Ast_Literal_RegExp);
        node.kind = .LITERAL_REGEXP;

        text := token.text;
        last_slash := find_index_from_right(text, "/");
        if last_slash != -1 && last_slash > 0 {
            node.pattern = slice(text, 1, last_slash - 1);
            node.flags   = slice(text, last_slash + 1, text.count - last_slash - 1);
        } else {
            node.pattern = "";
            node.flags   = "";
        }

        return xx node;
    }

    if token.type == .IDENTIFIER {
        if token.text == "function" {
            return xx parse_function_expression(parser);
        } else if token.text == "class" {
            return xx parse_class_expression(parser);
        } else if token.text == "super" {
            advance(parser);

            node := new_node(parser, Ast_Super_Expression);

            node.kind   = .SUPER_EXPRESSION;
            node.line   = token.line;
            node.column = token.column;

            return xx node;
        } else if token.text == "async" {
            old_current := parser.current;

            advance(parser);
            skip_whitespace_and_comments(parser);

            next_token := peek(parser);

            if next_token.type == .IDENTIFIER && next_token.text == "function" {
                function_expression := parse_function_expression(parser, is_async = true);

                return xx function_expression;
            } else if next_token.type == .IDENTIFIER || (next_token.type == .PUNCTUATION && next_token.text == "(") {
                is_arrow := false;

                if next_token.type == .IDENTIFIER {
                    token_index := parser.current;

                    while token_index < parser.tokens.count && (parser.tokens[token_index].type == .WHITESPACE || parser.tokens[token_index].type == .COMMENT) token_index += 1;

                    if token_index < parser.tokens.count && parser.tokens[token_index].text == "=>" is_arrow = true;
                } else {
                    depth := 1;
                    token_index := parser.current + 1;

                    while token_index < parser.tokens.count && depth > 0 {
                        if      parser.tokens[token_index].text == "(" depth += 1;
                        else if parser.tokens[token_index].text == ")" depth -= 1;

                        token_index += 1;
                    }

                    if depth == 0 {
                        while token_index < parser.tokens.count && (parser.tokens[token_index].type == .WHITESPACE || parser.tokens[token_index].type == .COMMENT) token_index += 1;

                        if token_index < parser.tokens.count && parser.tokens[token_index].text == "=>" is_arrow = true;
                    }
                }

                if is_arrow {
                    node := new_node(parser, Ast_Arrow_Function_Expression);

                    node.kind     = .ARROW_FUNCTION_EXPRESSION;
                    node.is_async = true;

                    if next_token.type == .IDENTIFIER {
                        parameter_token := advance(parser);
                        parameter := create_identifier(parameter_token);

                        array_add(*node.parameters, xx parameter);
                    } else {
                        advance(parser);

                        if !check(parser, ")") {
                            while true {
                                if parser.has_error break;
                                parameter := parse_parameter_item(parser);
                                array_add(*node.parameters, parameter);
                                if parameter.kind == .SPREAD_ELEMENT break;

                                skip_whitespace_and_comments(parser);
                                if !match(parser, ",") break;
                                skip_whitespace_and_comments(parser);
                                if check(parser, ")") break;
                            }
                        }

                        consume(parser, ")");
                    }

                    skip_whitespace_and_comments(parser);

                    consume(parser, "=>");

                    node.body = parse_arrow_body(parser);

                    return xx node;
                }
            }

            parser.current = old_current;
        } else if token.text == "new" {
            advance(parser);

            after_new := parser.current;
            skip_whitespace_and_comments(parser);
            if check(parser, ".") {
                advance(parser);
                skip_whitespace_and_comments(parser);
                property_token := peek(parser);
                if property_token.type != .IDENTIFIER || property_token.text != "target" {
                    report_parse_error(parser, property_token, "Expected 'target' after 'new.'");
                    return null;
                }
                advance(parser);
                if !parser.allow_new_target {
                    report_parse_error(parser, token, "new.target expression is not allowed here");
                    return null;
                }
                new_target_node := new_node(parser, Ast_Node);
                new_target_node.kind = .NEW_TARGET_EXPRESSION;
                new_target_node.line = token.line;
                new_target_node.column = token.column;
                return new_target_node;
            }
            parser.current = after_new;

            node := New(Ast_New_Expression);

            node.kind   = .NEW_EXPRESSION;
            node.line   = token.line;
            node.column = token.column;
            node.callee = parse_postfix(parser, allow_calls = false);

            skip_whitespace_and_comments(parser);
            if match(parser, "(") {
                if !check(parser, ")") {
                    while true {
                        skip_whitespace_and_comments(parser);

                        argument := parse_expression(parser);
                        array_add(*node.arguments, xx argument);

                        skip_whitespace_and_comments(parser);

                        if !match(parser, ",") break;

                        skip_whitespace_and_comments(parser);
                        if check(parser, ")") break;
                    }
                }

                consume(parser, ")");
            }

            return xx node;
        } else if token.text == "this" {
            advance(parser);

            node := New(Ast_Node);

            node.kind   = .THIS_EXPRESSION;
            node.line   = token.line;
            node.column = token.column;

            return node;
        } else if token.text == "import" {
            advance(parser);

            node := new_node(parser, Ast_Import_Expression);

            node.kind   = .IMPORT_EXPRESSION;
            node.line   = token.line;
            node.column = token.column;

            skip_whitespace_and_comments(parser);
            consume(parser, "(");

            skip_whitespace_and_comments(parser);
            node.argument = parse_expression(parser);

            skip_whitespace_and_comments(parser);
            consume(parser, ")");

            return xx node;
        }

        advance(parser);

        if parser.is_strict && is_strict_future_reserved_word(token.text) {
            report_parse_error(parser, token, tprint("SyntaxError: Reserved word '%' cannot be used as an identifier in strict mode", token.text));
        }

        node := New(Ast_Identifier);

        node.kind   = .IDENTIFIER;
        node.line   = token.line;
        node.column = token.column;
        node.name   = token.text;

        old_current := parser.current;

        skip_whitespace_and_comments(parser);

        if match(parser, "=>") {
            arrow := new_node(parser, Ast_Arrow_Function_Expression);

            arrow.kind   = .ARROW_FUNCTION_EXPRESSION;
            arrow.line   = node.line;
            arrow.column = node.column;

            array_add(*arrow.parameters, xx node);

            arrow.body = parse_arrow_body(parser);

            return xx arrow;
        }

        parser.current = old_current;

        return xx node;
    }

    if token.type == .PUNCTUATION && token.text == "`" {
        return xx parse_template_literal(parser);
    }

    if token.type == .PUNCTUATION && token.text == "(" {
        old_current := parser.current;

        advance(parser);

        depth := 1;
        token_index := parser.current;

        while token_index < parser.tokens.count && depth > 0 {
            if      parser.tokens[token_index].text == "(" depth += 1;
            else if parser.tokens[token_index].text == ")" depth -= 1;

            token_index += 1;
        }

        if depth == 0 {
            while token_index < parser.tokens.count && (parser.tokens[token_index].type == .WHITESPACE || parser.tokens[token_index].type == .COMMENT) token_index += 1;

            if token_index < parser.tokens.count && parser.tokens[token_index].text == "=>" {
                node := new_node(parser, Ast_Arrow_Function_Expression);
                node.kind = .ARROW_FUNCTION_EXPRESSION;

                if !check(parser, ")") {
                    while true {
                        if parser.has_error break;
                        parameter := parse_parameter_item(parser);
                        array_add(*node.parameters, parameter);
                        if parameter.kind == .SPREAD_ELEMENT break;

                        skip_whitespace_and_comments(parser);
                        if !match(parser, ",") break;
                        skip_whitespace_and_comments(parser);
                        if check(parser, ")") break;
                    }
                }

                consume(parser, ")");
                skip_whitespace_and_comments(parser);
                consume(parser, "=>");

                node.body = parse_arrow_body(parser);

                return xx node;
            }
        }

        parser.current = old_current;

        advance(parser);

        skip_whitespace_and_comments(parser);

        next_token := peek(parser);
        if next_token.type == .IDENTIFIER && next_token.text == "function" {
            old_current_index := parser.current;
            function_expression := parse_function_expression(parser);
            skip_whitespace_and_comments(parser);
            if check(parser, ")") {
                consume(parser, ")");
                return xx function_expression;
            }
            parser.current = old_current_index;
        }

        expression := parse_expression(parser);
        is_sequence := false;

        skip_whitespace_and_comments(parser);
        while check(parser, ",") {
            is_sequence = true;
            match(parser, ",");
            skip_whitespace_and_comments(parser);
            expression = parse_assignment(parser);
            skip_whitespace_and_comments(parser);
        }

        consume(parser, ")");

        if expression && expression.kind == .LITERAL_STRING {
            (cast(*Ast_Literal_String) expression).is_parenthesized = true;
        } else if is_sequence && expression && expression.kind == .IDENTIFIER {
            (cast(*Ast_Identifier) expression).is_sequence_expression = true;
        }

        return expression;
    }

    if token.type == .PUNCTUATION && token.text == "[" {
        advance(parser);

        node := New(Ast_Array_Literal);

        node.kind   = .ARRAY_LITERAL;
        node.line   = token.line;
        node.column = token.column;

        if !check(parser, "]") {
            while true {
                if parser.has_error break;
                skip_whitespace_and_comments(parser);

                if check(parser, "]") break;

                if check(parser, ",") {
                    array_add(*node.elements, null);
                    advance(parser);
                    continue;
                }

                if check(parser, "...") {
                    advance(parser);

                    spread_element := new_node(parser, Ast_Spread_Element);

                    spread_element.kind     = .SPREAD_ELEMENT;
                    spread_element.argument = parse_assignment(parser);

                    array_add(*node.elements, xx spread_element);
                } else {
                    element := parse_expression(parser);
                    array_add(*node.elements, xx element);
                }

                skip_whitespace_and_comments(parser);

                if !match(parser, ",") break;

                skip_whitespace_and_comments(parser);
                if check(parser, "]") break;
            }
        }

        consume(parser, "]");

        return xx node;
    }

    if token.type == .PUNCTUATION && token.text == "{" {
        advance(parser);

        node := New(Ast_Object_Literal);

        node.kind   = .OBJECT_LITERAL;
        node.line   = token.line;
        node.column = token.column;

        if !check(parser, "}") {
            while true {
                if parser.has_error break;
                skip_whitespace_and_comments(parser);

                if check(parser, "...") {
                    advance(parser);

                    spread_element := new_node(parser, Ast_Spread_Element);

                    spread_element.kind     = .SPREAD_ELEMENT;
                    spread_element.argument = parse_assignment(parser);

                    property := Ast_Object_Property.{
                        flags = .SPREAD,
                        value = xx spread_element,
                    };

                    array_add(*node.properties, property);
                } else {
                    is_async  := false;
                    is_getter := false;
                    is_setter := false;

                    first_token := peek(parser);
                    if first_token.type == .IDENTIFIER && first_token.text == "async" {
                        next_token := peek_non_whitespace(parser, 1);
                        if next_token.text == "*" {
                            is_async = true;
                        } else if next_token.text == "[" {
                            token_index := parser.current + 1;
                            bracket_depth := 0;
                            while token_index < parser.tokens.count {
                                if parser.tokens[token_index].text == "[" bracket_depth += 1;
                                else if parser.tokens[token_index].text == "]" {
                                    bracket_depth -= 1;
                                    if bracket_depth == 0 {
                                        next_token_index := token_index + 1;
                                        while next_token_index < parser.tokens.count && (parser.tokens[next_token_index].type == .WHITESPACE || parser.tokens[next_token_index].type == .COMMENT) {
                                            next_token_index += 1;
                                        }
                                        if next_token_index < parser.tokens.count && parser.tokens[next_token_index].text == "(" {
                                            is_async = true;
                                        }
                                        break;
                                    }
                                }
                                token_index += 1;
                            }
                        } else if next_token.type == .IDENTIFIER || next_token.type == .STRING || next_token.type == .NUMBER {
                            after_key_token := peek_non_whitespace(parser, 2);
                            if after_key_token.text == "(" {
                                is_async = true;
                            }
                        }

                        if is_async {
                            advance(parser);
                            skip_whitespace_and_comments(parser);
                        }
                    } else if first_token.type == .IDENTIFIER && (first_token.text == "get" || first_token.text == "set") {
                        next_token := peek_non_whitespace(parser, 1);
                        if next_token.text == "[" {
                            token_index := parser.current + 1;
                            bracket_depth := 0;
                            while token_index < parser.tokens.count {
                                if parser.tokens[token_index].text == "[" bracket_depth += 1;
                                else if parser.tokens[token_index].text == "]" {
                                    bracket_depth -= 1;
                                    if bracket_depth == 0 {
                                        next_token_index := token_index + 1;
                                        while next_token_index < parser.tokens.count && (parser.tokens[next_token_index].type == .WHITESPACE || parser.tokens[next_token_index].type == .COMMENT) {
                                            next_token_index += 1;
                                        }
                                        if next_token_index < parser.tokens.count && parser.tokens[next_token_index].text == "(" {
                                            if first_token.text == "get" is_getter = true;
                                            else                         is_setter = true;
                                        }
                                        break;
                                    }
                                }
                                token_index += 1;
                            }
                        } else if next_token.type == .IDENTIFIER || next_token.type == .STRING || next_token.type == .NUMBER {
                            after_key_token := peek_non_whitespace(parser, 2);
                            if after_key_token.text == "(" {
                                if first_token.text == "get" is_getter = true;
                                else                         is_setter = true;
                            }
                        }

                        if is_getter || is_setter {
                            advance(parser);
                            skip_whitespace_and_comments(parser);
                        }
                    }

                    key_token := peek(parser);
                    is_generator := false;

                    if key_token.type == .OPERATOR && key_token.text == "*" {
                        if is_getter || is_setter {
                            report_parse_error(parser, key_token, "Unexpected '*' in getter/setter");
                            break;
                        }
                        is_generator = true;
                        advance(parser);
                        skip_whitespace_and_comments(parser);
                        key_token = peek(parser);
                    }

                    is_computed := false;
                    key_expression: *Ast_Node = null;
                    key_text: string;

                    if key_token.text == "[" {
                        is_computed = true;
                        advance(parser); // consume [
                        skip_whitespace_and_comments(parser);
                        key_expression = parse_expression(parser);
                        skip_whitespace_and_comments(parser);
                        consume(parser, "]");
                    } else {
                        if key_token.type != .IDENTIFIER && key_token.type != .STRING && key_token.type != .NUMBER {
                            report_parse_error(parser, key_token, "Expected identifier, string, number, or '[' for object property key, but got % (%)", key_token.type, key_token.text);
                            break;
                        }

                        advance(parser);

                        if key_token.type == .STRING {
                            key_text = unescape_string(slice(key_token.text, 1, key_token.text.count - 2));
                        } else {
                            key_text = key_token.text;
                        }
                    }

                    skip_whitespace_and_comments(parser);

                    value: *Ast_Node;
                    is_method := false;

                    if is_getter || is_setter {
                        old_allow_new_target := parser.allow_new_target;
                        old_allow_super_property := parser.allow_super_property;
                        old_allow_super_call := parser.allow_super_call;
                        parser.allow_new_target = true;
                        parser.allow_super_property = true;
                        parser.allow_super_call = false;
                        defer {
                            parser.allow_new_target = old_allow_new_target;
                            parser.allow_super_property = old_allow_super_property;
                            parser.allow_super_call = old_allow_super_call;
                        }

                        consume(parser, "(");
                        function_expression := new_node(parser, Ast_Function_Expression);
                        function_expression.kind = .FUNCTION_EXPRESSION;
                        function_expression.has_home_object = true;

                        if is_setter {
                            skip_whitespace_and_comments(parser);
                            parameter_token := consume(parser, .IDENTIFIER);
                            parameter := create_identifier(parameter_token);
                            array_add(*function_expression.parameters, xx parameter);
                        }

                        skip_whitespace_and_comments(parser);
                        consume(parser, ")");
                        skip_whitespace_and_comments(parser);
                        function_expression.body = parse_block_statement(parser, is_function_body = true);

                        value = xx function_expression;
                    } else if match(parser, ":") {
                        if is_generator || is_async {
                            report_parse_error(parser, key_token, "Unexpected ':' after generator or async modifier");
                            break;
                        }

                        skip_whitespace_and_comments(parser);

                        value = parse_expression(parser);
                    } else if match(parser, "(") {
                        old_allow_new_target := parser.allow_new_target;
                        old_allow_super_property := parser.allow_super_property;
                        old_allow_super_call := parser.allow_super_call;
                        parser.allow_new_target = true;
                        parser.allow_super_property = true;
                        parser.allow_super_call = false;
                        defer {
                            parser.allow_new_target = old_allow_new_target;
                            parser.allow_super_property = old_allow_super_property;
                            parser.allow_super_call = old_allow_super_call;
                        }

                        is_method = true;
                        function_expression := new_node(parser, Ast_Function_Expression);
                        function_expression.kind = .FUNCTION_EXPRESSION;
                        function_expression.is_async = is_async;
                        function_expression.is_generator = is_generator;
                        function_expression.has_home_object = true;

                        if !check(parser, ")") {
                            while true {
                                if parser.has_error break;
                                parameter := parse_parameter_item(parser);
                                array_add(*function_expression.parameters, parameter);
                                if parameter.kind == .SPREAD_ELEMENT break;

                                skip_whitespace_and_comments(parser);
                                if !match(parser, ",") break;
                                skip_whitespace_and_comments(parser);
                                if check(parser, ")") break;
                            }
                        }

                        consume(parser, ")");
                        skip_whitespace_and_comments(parser);
                        function_expression.body = parse_block_statement(parser, is_function_body = true);
                        validate_function_parameters(parser, function_expression.parameters, xx function_expression.body, function_expression.is_async, function_expression.is_generator);

                        value = xx function_expression;
                    } else {
                        if is_computed {
                            report_parse_error(parser, peek(parser), "Computed property must have a value or method definition");
                            break;
                        }
                        if key_token.type != .IDENTIFIER {
                            report_parse_error(parser, key_token, "Expected ':' after property key, but got % (%)", parser.tokens[parser.current].type, parser.tokens[parser.current].text);
                            break;
                        }

                        identifier := create_identifier(key_token);

                        skip_whitespace_and_comments(parser);
                        if match(parser, "=") {
                            skip_whitespace_and_comments(parser);
                            right := parse_assignment(parser);

                            assignment := new_node(parser, Ast_Assignment_Expression);
                            assignment.kind = .ASSIGNMENT_EXPRESSION;
                            assignment.line = identifier.line;
                            assignment.column = identifier.column;
                            assignment.op = "=";
                            assignment.left = xx identifier;
                            assignment.right = right;

                            value = xx assignment;
                        } else {
                            value = xx identifier;
                        }
                    }

                    property_flags: Ast_Object_Property_Flags = 0;
                    if is_computed property_flags |= .COMPUTED;
                    if is_getter   property_flags |= .GETTER;
                    if is_setter   property_flags |= .SETTER;
                    if is_method   property_flags |= .METHOD;

                    property := Ast_Object_Property.{
                        key            = key_text,
                        key_expression = key_expression,
                        value          = value,
                        flags          = property_flags,
                    };

                    array_add(*node.properties, property);
                }

                skip_whitespace_and_comments(parser);

                if !match(parser, ",") break;

                skip_whitespace_and_comments(parser);
                if check(parser, "}") break;
            }
        }

        consume(parser, "}");

        return xx node;
    }

    report_parse_error(parser, token, "Unexpected token '%' (%)", token.text, token.type);

    return null;
}

parse_template_literal :: (parser: *Parser) -> *Ast_Template_Literal {
    node := new_node(parser, Ast_Template_Literal);
    node.kind = .TEMPLATE_LITERAL;

    consume(parser, "`");

    while !is_at_end(parser) && !check(parser, "`") {
        if peek(parser).type == .TEMPLATE_PART {
            part := advance(parser);
            array_add(*node.quasis, unescape_string(part.text));
        } else if check(parser, "${") {
            if node.quasis.count == node.expressions.count {
                array_add(*node.quasis, "");
            }

            advance(parser);

            expression := parse_expression(parser);
            array_add(*node.expressions, expression);

            consume(parser, "}");
        } else {
            break;
        }
    }

    if node.quasis.count == node.expressions.count {
        array_add(*node.quasis, "");
    }

    consume(parser, "`");

    return node;
}

parse_function_expression :: (parser: *Parser, is_async: bool = false) -> *Ast_Function_Expression {
    old_allow_new_target := parser.allow_new_target;
    old_allow_super_property := parser.allow_super_property;
    old_allow_super_call := parser.allow_super_call;
    parser.allow_new_target = true;
    parser.allow_super_property = false;
    parser.allow_super_call = false;
    defer {
        parser.allow_new_target = old_allow_new_target;
        parser.allow_super_property = old_allow_super_property;
        parser.allow_super_call = old_allow_super_call;
    }

    node := new_node(parser, Ast_Function_Expression);
    node.kind = .FUNCTION_EXPRESSION;
    node.is_async = is_async;

    consume(parser, .IDENTIFIER);

    skip_whitespace_and_comments(parser);
    if match(parser, "*") {
        node.is_generator = true;
        skip_whitespace_and_comments(parser);
    }

    if peek(parser).type == .IDENTIFIER {
        identifier_token := consume(parser, .IDENTIFIER);
        node.identifier = create_identifier(identifier_token);
        skip_whitespace_and_comments(parser);
    }

    consume(parser, "(");

    if !check(parser, ")") {
        while true {
            if parser.has_error break;
            parameter := parse_parameter_item(parser);
            array_add(*node.parameters, parameter);
            if parameter.kind == .SPREAD_ELEMENT break;

            skip_whitespace_and_comments(parser);
            if !match(parser, ",") break;
            skip_whitespace_and_comments(parser);
            if check(parser, ")") break;
        }
    }

    consume(parser, ")");

    skip_whitespace_and_comments(parser);

    node.body = parse_block_statement(parser, is_function_body = true);
    validate_function_parameters(parser, node.parameters, xx node.body, node.is_async, node.is_generator);

    return node;
}

parse_arrow_body :: (parser: *Parser) -> *Ast_Node {
    skip_whitespace_and_comments(parser);

    if check(parser, "{") {
        return xx parse_block_statement(parser, is_function_body = true);
    } else {
        return parse_expression(parser);
    }
}

is_at_end :: (parser: *Parser) -> bool {
    return parser.current >= parser.tokens.count;
}

peek :: (parser: *Parser) -> Token {
    if is_at_end(parser) {
        return .{ type = .EOF, text = "EOF", line = parser.last_token_line };
    }

    return parser.tokens[parser.current];
}

advance :: (parser: *Parser) -> Token {
    if !is_at_end(parser) {
        token := peek(parser);

        if token.type != .WHITESPACE && token.type != .COMMENT {
            parser.last_token_line = token.line;
        }

        parser.current += 1;
    }

    return parser.tokens[parser.current - 1];
}

check :: (parser: *Parser, text: string) -> bool {
    if is_at_end(parser) return false;
    return peek(parser).text == text;
}

match :: (parser: *Parser, text: string) -> bool {
    if check(parser, text) {
        advance(parser);
        return true;
    }

    return false;
}

peek_non_whitespace :: (parser: *Parser, offset: int = 0) -> Token {
    token_index := parser.current;
    non_whitespace_count := 0;
    while token_index < parser.tokens.count {
        if parser.tokens[token_index].type != .WHITESPACE && parser.tokens[token_index].type != .COMMENT {
            if non_whitespace_count == offset return parser.tokens[token_index];
            non_whitespace_count += 1;
        }
        token_index += 1;
    }
    return .{};
}

consume :: (parser: *Parser, type: Token_Type) -> Token {
    token := peek(parser);

    if token.type == type return advance(parser);

    report_parse_error(parser, token, "Expected token type %, but got % (%)", type, token.type, token.text);

    return .{};
}

consume :: (parser: *Parser, text: string) -> Token {
    token := peek(parser);

    if token.text == text return advance(parser);

    report_parse_error(parser, token, "Expected token text '%', but got '%' (%)", text, token.text, token.type);

    return .{};
}

can_insert_semicolon :: (parser: *Parser) -> bool {
    if is_at_end(parser)  return true;
    if check(parser, ";") return true;
    if check(parser, "}") return true;

    old_current := parser.current;

    defer parser.current = old_current;

    while !is_at_end(parser) {
        token := peek(parser);

        if token.type == .WHITESPACE || token.type == .COMMENT {
            parser.current += 1;
        } else {
            return token.line > parser.last_token_line;
        }
    }

    return true;
}

consume_semicolon :: (parser: *Parser) {
    if match(parser, ";")           return;
    if can_insert_semicolon(parser) return;

    report_parse_error(parser, peek(parser), "Expected ';' for automatic semicolon insertion, but none was found");
}

skip_whitespace_and_comments :: (parser: *Parser) {
    while !is_at_end(parser) {
        token := peek(parser);

        if token.type == .WHITESPACE || token.type == .COMMENT {
            advance(parser);
        } else {
            break;
        }
    }
}

parse_import_statement :: (parser: *Parser) -> *Ast_Import_Statement {
    node := new_node(parser, Ast_Import_Statement);
    node.kind = .IMPORT_STATEMENT;

    consume(parser, "import");
    skip_whitespace_and_comments(parser);

    if peek(parser).type == .STRING {
        node.source = cast(*Ast_Literal_String) parse_primary(parser);

        skip_whitespace_and_comments(parser);
        match(parser, ";");

        return node;
    }

    if match(parser, "*") {
        skip_whitespace_and_comments(parser);
        consume(parser, "as");
        skip_whitespace_and_comments(parser);

        identifier_token := consume(parser, .IDENTIFIER);
        identifier := create_identifier(identifier_token);

        node.namespace_import = identifier;
    } else if match(parser, "{") {
        while !check(parser, "}") {
            skip_whitespace_and_comments(parser);

            imported_token := consume(parser, .IDENTIFIER);
            imported := create_identifier(imported_token);

            local := imported;

            skip_whitespace_and_comments(parser);

            if match(parser, "as") {
                skip_whitespace_and_comments(parser);

                local_token := consume(parser, .IDENTIFIER);
                local        = New(Ast_Identifier);

                local.kind   = .IDENTIFIER;
                local.name   = local_token.text;
                local.line   = local_token.line;
                local.column = local_token.column;
            }

            array_add(*node.specifiers, .{imported, local});

            skip_whitespace_and_comments(parser);

            if !match(parser, ",") break;

            skip_whitespace_and_comments(parser);
            if check(parser, "}") break;
        }

        skip_whitespace_and_comments(parser);
        consume(parser, "}");
    } else {
        default_token      := consume(parser, .IDENTIFIER);
        default_identifier := create_identifier(default_token);

        node.default_import = default_identifier;

        skip_whitespace_and_comments(parser);

        if match(parser, ",") {
            skip_whitespace_and_comments(parser);

            if match(parser, "*") {
                skip_whitespace_and_comments(parser);
                consume(parser, "as");
                skip_whitespace_and_comments(parser);

                identifier_token := consume(parser, .IDENTIFIER);
                identifier := create_identifier(identifier_token);

                node.namespace_import = identifier;
            } else {
                consume(parser, "{");

                while !check(parser, "}") {
                    skip_whitespace_and_comments(parser);

                    imported_token := consume(parser, .IDENTIFIER);
                    imported := create_identifier(imported_token);

                    local := imported;

                    skip_whitespace_and_comments(parser);

                    if match(parser, "as") {
                        skip_whitespace_and_comments(parser);

                        local_token := consume(parser, .IDENTIFIER);
                        local        = New(Ast_Identifier);

                        local.kind   = .IDENTIFIER;
                        local.name   = local_token.text;
                        local.line   = local_token.line;
                        local.column = local_token.column;
                    }

                    array_add(*node.specifiers, .{imported, local});

                    skip_whitespace_and_comments(parser);

                    if !match(parser, ",") break;

                    skip_whitespace_and_comments(parser);
                    if check(parser, "}") break;
                }

                skip_whitespace_and_comments(parser);
                consume(parser, "}");
            }
        }
    }

    skip_whitespace_and_comments(parser);
    consume(parser, "from");
    skip_whitespace_and_comments(parser);

    source_token := consume(parser, .STRING);
    if parser.has_error return node;

    source := New(Ast_Literal_String);

    source.kind   = .LITERAL_STRING;
    source.line   = source_token.line;
    source.column = source_token.column;
    source.value  = slice(source_token.text, 1, source_token.text.count - 2);

    node.source = source;

    skip_whitespace_and_comments(parser);
    match(parser, ";");

    return node;
}

parse_export_statement :: (parser: *Parser) -> *Ast_Export_Statement {
    node := new_node(parser, Ast_Export_Statement);
    node.kind = .EXPORT_STATEMENT;

    consume(parser, "export");
    skip_whitespace_and_comments(parser);

    if match(parser, "default") {
        node.is_default = true;

        skip_whitespace_and_comments(parser);

        node.declaration = parse_expression(parser);
    } else if match(parser, "*") {
        skip_whitespace_and_comments(parser);
        consume(parser, "from");
        skip_whitespace_and_comments(parser);

        source_token := consume(parser, .STRING);
        if parser.has_error return node;

        source := New(Ast_Literal_String);

        source.kind   = .LITERAL_STRING;
        source.line   = source_token.line;
        source.column = source_token.column;
        source.value  = slice(source_token.text, 1, source_token.text.count - 2);

        node.source = source;
    } else if match(parser, "{") {
        while !check(parser, "}") {
            skip_whitespace_and_comments(parser);

            local_token := consume(parser, .IDENTIFIER);
            local := create_identifier(local_token);

            exported := local;

            skip_whitespace_and_comments(parser);

            if match(parser, "as") {
                skip_whitespace_and_comments(parser);

                exported_token := consume(parser, .IDENTIFIER);
                exported        = New(Ast_Identifier);

                exported.kind   = .IDENTIFIER;
                exported.name   = exported_token.text;
                exported.line   = exported_token.line;
                exported.column = exported_token.column;
            }

            array_add(*node.specifiers, .{local, exported});

            skip_whitespace_and_comments(parser);

            if !match(parser, ",") break;

            skip_whitespace_and_comments(parser);
            if check(parser, "}") break;
        }

        skip_whitespace_and_comments(parser);
        consume(parser, "}");

        skip_whitespace_and_comments(parser);

        if match(parser, "from") {
            skip_whitespace_and_comments(parser);

            source_token := consume(parser, .STRING);
            if parser.has_error return node;

            source := New(Ast_Literal_String);

            source.kind   = .LITERAL_STRING;
            source.line   = source_token.line;
            source.column = source_token.column;
            source.value  = slice(source_token.text, 1, source_token.text.count - 2);

            node.source = source;
        }
    } else {
        node.declaration = parse_statement(parser);
    }

    skip_whitespace_and_comments(parser);

    if !node.declaration || node.is_default consume_semicolon(parser);

    return node;
}

parse_class_declaration :: (parser: *Parser) -> *Ast_Class_Declaration {
    node := new_node(parser, Ast_Class_Declaration);
    node.kind = .CLASS_DECLARATION;

    consume(parser, "class");
    skip_whitespace_and_comments(parser);

    if peek(parser).type == .IDENTIFIER && peek(parser).text != "extends" {
        identifier_token := consume(parser, .IDENTIFIER);
        identifier := create_identifier(identifier_token);

        node.identifier = xx identifier;

        skip_whitespace_and_comments(parser);
    }

    if match(parser, "extends") {
        skip_whitespace_and_comments(parser);

        node.super_class = parse_expression(parser);

        skip_whitespace_and_comments(parser);
    }

    node.body = parse_class_body(parser, is_derived = node.super_class != null);

    return node;
}

parse_class_expression :: (parser: *Parser) -> *Ast_Class_Expression {
    node := new_node(parser, Ast_Class_Expression);
    node.kind = .CLASS_EXPRESSION;

    consume(parser, "class");
    skip_whitespace_and_comments(parser);

    if peek(parser).type == .IDENTIFIER && peek(parser).text != "extends" {
        identifier_token := consume(parser, .IDENTIFIER);
        identifier := create_identifier(identifier_token);

        node.identifier = xx identifier;

        skip_whitespace_and_comments(parser);
    }

    if match(parser, "extends") {
        skip_whitespace_and_comments(parser);

        node.super_class = parse_expression(parser);

        skip_whitespace_and_comments(parser);
    }

    node.body = parse_class_body(parser, is_derived = node.super_class != null);

    return node;
}

parse_class_body :: (parser: *Parser, is_derived: bool = false) -> *Ast_Class_Body {
    node := new_node(parser, Ast_Class_Body);
    node.kind = .CLASS_BODY;

    consume(parser, "{");
    skip_whitespace_and_comments(parser);

    while !is_at_end(parser) && !check(parser, "}") {
        if check(parser, ";") {
            advance(parser);
            skip_whitespace_and_comments(parser);

            continue;
        }

        if parser.has_error break;

        method_definition := parse_method_definition(parser, is_derived = is_derived);
        array_add(*node.body, method_definition);

        skip_whitespace_and_comments(parser);
    }

    consume(parser, "}");

    return node;
}

parse_method_definition :: (parser: *Parser, is_derived: bool = false) -> *Ast_Method_Definition {
    node := new_node(parser, Ast_Method_Definition);

    node.kind        = .METHOD_DEFINITION;
    node.is_static   = false;
    node.method_kind = .METHOD;

    if match(parser, "static") {
        skip_whitespace_and_comments(parser);

        if check(parser, "(") {
            parser.current -= 1;

            identifier := New(Ast_Identifier);

            identifier.kind   = .IDENTIFIER;
            identifier.name   = "static";
            identifier.line   = node.line;
            identifier.column = node.column;

            node.key = xx identifier;
        } else {
            node.is_static = true;
        }
    }

    if !node.key && match(parser, "get") {
        skip_whitespace_and_comments(parser);
        if check(parser, "(") {
            parser.current -= 1;
            identifier := New(Ast_Identifier);
            identifier.kind   = .IDENTIFIER;
            identifier.name   = "get";
            identifier.line   = node.line;
            identifier.column = node.column;
            node.key = xx identifier;
        } else {
            node.method_kind = .GET;
        }
    } else if !node.key && match(parser, "set") {
        skip_whitespace_and_comments(parser);
        if check(parser, "(") {
            parser.current -= 1;
            identifier := New(Ast_Identifier);
            identifier.kind   = .IDENTIFIER;
            identifier.name   = "set";
            identifier.line   = node.line;
            identifier.column = node.column;
            node.key = xx identifier;
        } else {
            node.method_kind = .SET;
        }
    }

    is_async := false;
    if !node.key && node.method_kind == .METHOD && match(parser, "async") {
        skip_whitespace_and_comments(parser);
        if check(parser, "(") {
            parser.current -= 1;
            identifier := New(Ast_Identifier);
            identifier.kind   = .IDENTIFIER;
            identifier.name   = "async";
            identifier.line   = node.line;
            identifier.column = node.column;
            node.key = xx identifier;
        } else {
            is_async = true;
        }
    }

    is_generator := false;
    if !node.key && node.method_kind == .METHOD && match(parser, "*") {
        is_generator = true;
        skip_whitespace_and_comments(parser);
    }

    if !node.key {
        skip_whitespace_and_comments(parser);
        token := peek(parser);
        if token.text == "[" {
            node.computed = true;
            advance(parser); // consume [
            skip_whitespace_and_comments(parser);
            node.key = parse_expression(parser);
            skip_whitespace_and_comments(parser);
            consume(parser, "]");
        } else if token.type == .IDENTIFIER {
            identifier_token := consume(parser, .IDENTIFIER);
            identifier := create_identifier(identifier_token);

            node.key = xx identifier;

            if identifier.name == "prototype" && node.is_static {
                report_parse_error(parser, identifier_token, "Classes may not have a static property named 'prototype'");
            }

            if identifier.name == "constructor" && !node.is_static && node.method_kind == .METHOD {
                node.method_kind = .CONSTRUCTOR;
            }
        } else if token.type == .STRING {
            literal_token := advance(parser);
            string_literal := new_node(parser, Ast_Literal_String);
            string_literal.kind = .LITERAL_STRING;
            string_literal.value = unescape_string(slice(literal_token.text, 1, literal_token.text.count - 2));
            node.key = xx string_literal;
        } else if token.type == .NUMBER {
            literal_token := advance(parser);
            number_literal := new_node(parser, Ast_Literal_Number);
            number_literal.kind = .LITERAL_NUMBER;
            number_literal.value = parse_number_literal(literal_token.text);
            node.key = xx number_literal;
        } else {
            report_parse_error(parser, token, "Expected identifier, string, number, or '[' for class method name, but got % (%)", token.type, token.text);
        }
    }

    skip_whitespace_and_comments(parser);

    is_constructor := !node.is_static && node.method_kind == .CONSTRUCTOR;
    old_allow_new_target := parser.allow_new_target;
    old_allow_super_property := parser.allow_super_property;
    old_allow_super_call := parser.allow_super_call;
    parser.allow_new_target = true;
    parser.allow_super_property = true;
    parser.allow_super_call = is_derived && is_constructor;
    defer {
        parser.allow_new_target = old_allow_new_target;
        parser.allow_super_property = old_allow_super_property;
        parser.allow_super_call = old_allow_super_call;
    }

    function_expression := new_node(parser, Ast_Function_Expression);
    function_expression.kind = .FUNCTION_EXPRESSION;
    function_expression.is_async = is_async;
    function_expression.is_generator = is_generator;
    function_expression.has_home_object = true;
    function_expression.is_derived_constructor = is_derived && is_constructor;

    consume(parser, "(");

    if !check(parser, ")") {
        while true {
            if parser.has_error break;
            parameter := parse_parameter_item(parser);
            array_add(*function_expression.parameters, parameter);
            if parameter.kind == .SPREAD_ELEMENT break;

            skip_whitespace_and_comments(parser);
            if !match(parser, ",") break;
            skip_whitespace_and_comments(parser);
            if check(parser, ")") break;
        }
    }

    consume(parser, ")");
    skip_whitespace_and_comments(parser);

    function_expression.body = parse_block_statement(parser, is_function_body = true);
    validate_function_parameters(parser, function_expression.parameters, xx function_expression.body, function_expression.is_async, function_expression.is_generator);
    node.value = xx function_expression;

    return node;
}

report_parse_error :: (parser: *Parser, token: Token, message: string, arguments: ..Any) {
    if parser.has_error return;
    parser.has_error = true;

    builder: String_Builder;
    builder.allocator = temp;

    print_to_builder(*builder, "Unknown JavaScript: Parse Error at line %, column %: ", token.line, token.column);
    print_to_builder(*builder, message, ..arguments);
    print_to_builder(*builder, "\n\n");

    line      := token.line;
    column    := token.column;
    error_pointer := token.text.data;
    code      := parser.code;

    if !error_pointer || error_pointer < code.data || error_pointer > code.data + code.count {
        error_pointer = ifx code.count > 0 then code.data else null;
    }

    if !error_pointer {
        parser.error_message = builder_to_string(*builder);
        return;
    }

    line_start := error_pointer;
    while line_start > code.data && (line_start - 1).* != "\n" {
        line_start -= 1;
    }

    line_end := error_pointer;
    while line_end < code.data + code.count && line_end.* != "\n" {
        line_end += 1;
    }

    previous_line_start: *u8;
    previous_line_end:   *u8;

    if line_start > code.data {
        previous_line_end = line_start - 1;
        previous_line_start = previous_line_end;

        while previous_line_start > code.data && (previous_line_start - 1).* != "\n" {
            previous_line_start -= 1;
        }
    }

    next_line_start: *u8;
    next_line_end:   *u8;

    if line_end < code.data + code.count {
        next_line_start = line_end + 1;
        next_line_end = next_line_start;

        while next_line_end < code.data + code.count && next_line_end.* != "\n" {
            next_line_end += 1;
        }
    }

    if previous_line_start {
        text := string.{
            data  = previous_line_start,
            count = previous_line_end - previous_line_start,
        };

        print_to_builder(*builder, "%: %\n", line - 1, text);
    }

    {
        text := string.{
            data = line_start,
            count = line_end - line_start,
        };

        print_to_builder(*builder, "%: %\n", line, text);
    }

    prefix_length  := 0;
    temporary_line := line;

    if temporary_line == 0 prefix_length = 1;
    else while temporary_line > 0 { temporary_line /= 10; prefix_length += 1; }

    prefix_length += 2;

    for 1..prefix_length + column - 1 print_to_builder(*builder, " ");
    print_to_builder(*builder, "^\n");

    if next_line_start {
        text := string.{
            data  = next_line_start,
            count = next_line_end - next_line_start,
        };

        print_to_builder(*builder, "%: %\n", line + 1, text);
    }

    print_to_builder(*builder, "\n");

    parser.error_message = builder_to_string(*builder);
}

unescape_string :: (source_string: string) -> string {
    if !contains(source_string, "\\") return copy_string(source_string);

    builder: String_Builder;

    index := 0;

    while index < source_string.count {
        if source_string[index] == #char "\\" && index + 1 < source_string.count {
            index += 1;
            character := source_string[index];
            if character == {
                case #char "n";  append(*builder, "\n");
                case #char "r";  append(*builder, "\r");
                case #char "t";  append(*builder, "\t");
                case #char "b";  append(*builder, "\x08");
                case #char "f";  append(*builder, "\x0c");
                case #char "v";  append(*builder, "\x0b");
                case #char "0";  append(*builder, "\x00");
                case #char "\\"; append(*builder, "\\");
                case #char "\""; append(*builder, "\"");
                case #char "'";  append(*builder, "'");
                case #char "`";  append(*builder, "`");
                case #char "/";  append(*builder, "/");
                case #char "x";
                    if index + 2 < source_string.count {
                        hex_digit_1 := hex_value(source_string[index+1]);
                        hex_digit_2 := hex_value(source_string[index+2]);
                        if hex_digit_1 >= 0 && hex_digit_2 >= 0 {
                            byte_value := cast(u8) ((hex_digit_1 << 4) | hex_digit_2);
                            append(*builder, byte_value);
                            index += 2;
                        } else {
                            append(*builder, character);
                        }
                    } else {
                        append(*builder, character);
                    }
                case #char "u";
                    if index + 5 < source_string.count && source_string[index+1] == #char "{" {
                        end_index := index + 2;
                        code_point_value: u32 = 0;
                        valid := true;
                        while end_index < source_string.count && source_string[end_index] != #char "}" {
                            hex_character_value := hex_value(source_string[end_index]);
                            if hex_character_value < 0 { valid = false; break; }
                            code_point_value = (code_point_value << 4) | cast(u32) hex_character_value;
                            end_index += 1;
                        }
                        if valid && end_index < source_string.count && source_string[end_index] == #char "}" {
                            append_utf8_code_point_builder(*builder, code_point_value);
                            index = end_index;
                        } else {
                            append(*builder, character);
                        }
                    } else if index + 4 < source_string.count {
                        hex_digit_1 := hex_value(source_string[index+1]);
                        hex_digit_2 := hex_value(source_string[index+2]);
                        hex_digit_3 := hex_value(source_string[index+3]);
                        hex_digit_4 := hex_value(source_string[index+4]);
                        if hex_digit_1 >= 0 && hex_digit_2 >= 0 && hex_digit_3 >= 0 && hex_digit_4 >= 0 {
                            code_point_value := cast(u32) ((hex_digit_1 << 12) | (hex_digit_2 << 8) | (hex_digit_3 << 4) | hex_digit_4);
                            append_utf8_code_point_builder(*builder, code_point_value);
                            index += 4;
                        } else {
                            append(*builder, character);
                        }
                    } else {
                        append(*builder, character);
                    }
                case; append(*builder, character);
            }
        } else {
            append(*builder, source_string[index]);
        }

        index += 1;
    }

    return builder_to_string(*builder);
}

strip_underscores :: (text: string) -> string {
    if find_index_from_left(text, #char "_") == -1 return text;
    buffer := cast(*u8) talloc(text.count);
    filtered_count := 0;
    for index: 0..text.count-1 {
        if text[index] != #char "_" {
            buffer[filtered_count] = text[index];
            filtered_count += 1;
        }
    }
    result_string: string;
    result_string.data = buffer;
    result_string.count = filtered_count;
    return result_string;
}

hex_value :: (character: u8) -> int {
    if character >= #char "0" && character <= #char "9" return character - #char "0";
    if character >= #char "a" && character <= #char "f" return character - #char "a" + 10;
    if character >= #char "A" && character <= #char "F" return character - #char "A" + 10;
    return -1;
}

append_utf8_code_point_builder :: (builder: *String_Builder, code_point: u32) {
    if code_point < 0x80 {
        append(builder, cast(u8) code_point);
    } else if code_point < 0x800 {
        append(builder, cast(u8) (0xC0 | (code_point >> 6)));
        append(builder, cast(u8) (0x80 | (code_point & 0x3F)));
    } else if code_point < 0x10000 {
        append(builder, cast(u8) (0xE0 | (code_point >> 12)));
        append(builder, cast(u8) (0x80 | ((code_point >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (code_point & 0x3F)));
    } else {
        append(builder, cast(u8) (0xF0 | (code_point >> 18)));
        append(builder, cast(u8) (0x80 | ((code_point >> 12) & 0x3F)));
        append(builder, cast(u8) (0x80 | ((code_point >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (code_point & 0x3F)));
    }
}

Parser :: struct {
    code:    string;
    tokens:  [] Token;
    current: int;

    last_token_line: int;

    has_error: bool;
    error_message: string;

    allow_in: bool = true;
    is_strict: bool = false;
    allow_module_declarations: bool = true;
    allow_new_target: bool = false;
    allow_super_property: bool = false;
    allow_super_call: bool = false;
    in_function_body: bool = false;
}
