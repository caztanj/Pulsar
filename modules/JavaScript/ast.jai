has_use_strict_directive :: (tokens: [] Token) -> bool {
    i := 0;
    while i < tokens.count && (tokens[i].type == .WHITESPACE || tokens[i].type == .COMMENT) {
        i += 1;
    }
    while i < tokens.count {
        if tokens[i].type == .STRING {
            str_text := tokens[i].text;
            if str_text == "\"use strict\"" || str_text == "'use strict'" {
                return true;
            }
            i += 1;
            while i < tokens.count && (tokens[i].type == .WHITESPACE || tokens[i].type == .COMMENT) {
                i += 1;
            }
            if i < tokens.count && tokens[i].type == .PUNCTUATION && tokens[i].text == ";" {
                i += 1;
            }
            while i < tokens.count && (tokens[i].type == .WHITESPACE || tokens[i].type == .COMMENT) {
                i += 1;
            }
        } else {
            break;
        }
    }
    return false;
}

build_ast :: (code: string, tokens: [] Token, is_strict: bool = false) -> *Ast_Program {
    parser := Parser.{
        code      = code,
        tokens    = tokens,
        is_strict = is_strict || has_use_strict_directive(tokens),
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

create_identifier :: inline (token: Token) -> *Ast_Identifier {
    identifier := New(Ast_Identifier);
    identifier.kind   = .IDENTIFIER;
    identifier.name   = token.text;
    identifier.line   = token.line;
    identifier.column = token.column;
    return identifier;
}

new_node :: (parser: *Parser, $T: Type) -> *T {
    node := New(T);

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

            next := peek(parser);

            if next.type == .IDENTIFIER && next.text == "function" {
                func := parse_function_declaration(parser, is_async = true);

                return xx func;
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
                parser.current = old_current;
                return xx parse_import_statement(parser);
            }
        } else if token.text == "export" {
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

            next := peek(parser);
            if next.type == .IDENTIFIER && next.line == token.line {
                node.label = next.text;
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

            next := peek(parser);
            if next.type == .IDENTIFIER && next.line == token.line {
                node.label = next.text;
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
        advance(parser);
        return null;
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

parse_block_statement :: (parser: *Parser) -> *Ast_Block_Statement {
    node := new_node(parser, Ast_Block_Statement);
    node.kind = .BLOCK_STATEMENT;

    consume(parser, "{");

    old_strict := parser.is_strict;
    if !parser.is_strict {
        t := parser.current;
        while t < parser.tokens.count && (parser.tokens[t].type == .WHITESPACE || parser.tokens[t].type == .COMMENT) {
            t += 1;
        }
        if t < parser.tokens.count && parser.tokens[t].type == .STRING && (parser.tokens[t].text == "\"use strict\"" || parser.tokens[t].text == "'use strict'") {
            parser.is_strict = true;
        }
    }
    defer parser.is_strict = old_strict;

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

    node.then_branch = parse_statement(parser);

    skip_whitespace_and_comments(parser);

    if match(parser, "else") {
        skip_whitespace_and_comments(parser);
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

        next := peek(parser);

        if next.type == .IDENTIFIER || (next.type == .PUNCTUATION && (next.text == "[" || next.text == "{")) {
            if next.type == .IDENTIFIER {
                advance(parser);
            } else {
                depth := 0;

                while !is_at_end(parser) {
                    t := advance(parser);

                    if      t.text == "[" || t.text == "{" depth += 1;
                    else if t.text == "]" || t.text == "}" depth -= 1;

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
                t := advance(parser);

                if      t.text == "[" || t.text == "{" depth += 1;
                else if t.text == "]" || t.text == "}" depth -= 1;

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
            decl := new_node(parser, Ast_Variable_Declaration);
            decl.kind = .VARIABLE_DECLARATION;
            decl.declaration_type = advance(parser).text;

            skip_whitespace_and_comments(parser);

            next := peek(parser);

            declarator := new_node(parser, Ast_Variable_Declarator);
            declarator.kind = .VARIABLE_DECLARATOR;

            if next.type == .PUNCTUATION && (next.text == "[" || next.text == "{") {
                declarator.identifier = parse_primary(parser);
            } else {
                identifier_token := consume(parser, .IDENTIFIER);
                identifier := create_identifier(identifier_token);

                declarator.identifier = xx identifier;
            }
            array_add(*decl.declarations, declarator);

            if is_for_of {
                (cast(*Ast_For_Of_Statement) node).left = xx decl;
            } else {
                (cast(*Ast_For_In_Statement) node).left = xx decl;
            }
        } else {
            left_expr := parse_expression(parser);
            if is_for_of {
                (cast(*Ast_For_Of_Statement) node).left = left_expr;
            } else {
                (cast(*Ast_For_In_Statement) node).left = left_expr;
            }
        }

        parser.allow_in = old_allow_in;

        skip_whitespace_and_comments(parser);
        if is_for_of consume(parser, "of");
        else         consume(parser, "in");

        right_expr := parse_expression(parser);
        if is_for_of {
            (cast(*Ast_For_Of_Statement) node).right = right_expr;
        } else {
            (cast(*Ast_For_In_Statement) node).right = right_expr;
        }

        consume(parser, ")");

        skip_whitespace_and_comments(parser);

        body_expr := parse_statement(parser);
        if is_for_of {
            (cast(*Ast_For_Of_Statement) node).body = body_expr;
        } else {
            (cast(*Ast_For_In_Statement) node).body = body_expr;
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

    node.body = parse_statement(parser);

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
        spread := new_node(parser, Ast_Spread_Element);
        spread.kind = .SPREAD_ELEMENT;
        skip_whitespace_and_comments(parser);
        tok := peek(parser);
        if tok.type == .PUNCTUATION && (tok.text == "[" || tok.text == "{") {
            spread.argument = parse_primary(parser);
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
            spread.argument = xx parameter;
        }
        return xx spread;
    }

    target: *Ast_Node;
    tok := peek(parser);
    if tok.type == .PUNCTUATION && (tok.text == "[" || tok.text == "{") {
        target = parse_primary(parser);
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
        target = xx parameter;
    }

    skip_whitespace_and_comments(parser);
    if match(parser, "=") {
        skip_whitespace_and_comments(parser);
        initializer := parse_assignment(parser);
        assign := new_node(parser, Ast_Assignment_Expression);
        assign.kind = .ASSIGNMENT_EXPRESSION;
        assign.left = target;
        assign.right = initializer;
        assign.op = "=";
        return xx assign;
    }

    return target;
}

parse_function_declaration :: (parser: *Parser, is_async: bool = false) -> *Ast_Function_Declaration {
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
            param := parse_parameter_item(parser);
            array_add(*function_declaration.parameters, param);
            if param.kind == .SPREAD_ELEMENT break;

            skip_whitespace_and_comments(parser);
            if !match(parser, ",") break;
            skip_whitespace_and_comments(parser);
            if check(parser, ")") break;
        }
    }

    skip_whitespace_and_comments(parser);
    consume(parser, ")");

    skip_whitespace_and_comments(parser);

    function_declaration.body = parse_block_statement(parser);
    validate_function_parameters(parser, function_declaration.parameters, xx function_declaration.body, function_declaration.is_async, function_declaration.is_generator);

    return function_declaration;
}

node_contains_await :: (node: *Ast_Node) -> bool {
    if !node return false;
    if node.kind == .AWAIT_EXPRESSION return true;

    if node.kind == .ASSIGNMENT_EXPRESSION {
        assign := cast(*Ast_Assignment_Expression) node;
        return node_contains_await(assign.left) || node_contains_await(assign.right);
    }
    if node.kind == .BINARY_EXPRESSION {
        bin := cast(*Ast_Binary_Expression) node;
        return node_contains_await(bin.left) || node_contains_await(bin.right);
    }
    if node.kind == .UNARY_EXPRESSION {
        un := cast(*Ast_Unary_Expression) node;
        return node_contains_await(un.right);
    }
    if node.kind == .YIELD_EXPRESSION {
        yield_expr := cast(*Ast_Yield_Expression) node;
        return node_contains_await(yield_expr.argument);
    }
    if node.kind == .CALL_EXPRESSION {
        call_expr := cast(*Ast_Call_Expression) node;
        if node_contains_await(call_expr.callee) return true;
        for call_expr.arguments if node_contains_await(it) return true;
    }
    if node.kind == .SPREAD_ELEMENT {
        spread := cast(*Ast_Spread_Element) node;
        return node_contains_await(spread.argument);
    }
    if node.kind == .ARRAY_LITERAL {
        arr := cast(*Ast_Array_Literal) node;
        for arr.elements if node_contains_await(it) return true;
    }
    if node.kind == .OBJECT_LITERAL {
        obj := cast(*Ast_Object_Literal) node;
        for obj.properties {
            if node_contains_await(it.key_expr) || node_contains_await(it.value) return true;
        }
    }
    return false;
}

node_contains_yield :: (node: *Ast_Node) -> bool {
    if !node return false;
    if node.kind == .YIELD_EXPRESSION return true;

    if node.kind == .ASSIGNMENT_EXPRESSION {
        assign := cast(*Ast_Assignment_Expression) node;
        return node_contains_yield(assign.left) || node_contains_yield(assign.right);
    }
    if node.kind == .BINARY_EXPRESSION {
        bin := cast(*Ast_Binary_Expression) node;
        return node_contains_yield(bin.left) || node_contains_yield(bin.right);
    }
    if node.kind == .UNARY_EXPRESSION {
        un := cast(*Ast_Unary_Expression) node;
        return node_contains_yield(un.right);
    }
    if node.kind == .AWAIT_EXPRESSION {
        yield_expr := cast(*Ast_Yield_Expression) node;
        return node_contains_yield(yield_expr.argument);
    }
    if node.kind == .CALL_EXPRESSION {
        call_expr := cast(*Ast_Call_Expression) node;
        if node_contains_yield(call_expr.callee) return true;
        for call_expr.arguments if node_contains_yield(it) return true;
    }
    if node.kind == .SPREAD_ELEMENT {
        spread := cast(*Ast_Spread_Element) node;
        return node_contains_yield(spread.argument);
    }
    if node.kind == .ARRAY_LITERAL {
        arr := cast(*Ast_Array_Literal) node;
        for arr.elements if node_contains_yield(it) return true;
    }
    if node.kind == .OBJECT_LITERAL {
        obj := cast(*Ast_Object_Literal) node;
        for obj.properties {
            if node_contains_yield(it.key_expr) || node_contains_yield(it.value) return true;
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
    for p: parameters {
        if !p continue;
        param_name := "";

        if p.kind == .IDENTIFIER {
            param_name = (cast(*Ast_Identifier) p).name;
        } else if p.kind == .SPREAD_ELEMENT {
            spread := cast(*Ast_Spread_Element) p;
            if spread.argument && spread.argument.kind == .IDENTIFIER {
                param_name = (cast(*Ast_Identifier) spread.argument).name;
            }
        } else if p.kind == .ASSIGNMENT_EXPRESSION {
            assign_pat := cast(*Ast_Assignment_Expression) p;
            if assign_pat.left && assign_pat.left.kind == .IDENTIFIER {
                param_name = (cast(*Ast_Identifier) assign_pat.left).name;
            }
        }

        if param_name.count > 0 && is_reserved_word(param_name) {
            tok := Token.{ line = p.line, column = p.column, text = param_name };
            report_parse_error(parser, tok, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name", param_name));
            return;
        }
    }

    if is_async {
        for p: parameters {
            if node_contains_await(p) {
                tok := Token.{ line = p.line, column = p.column, text = "await" };
                report_parse_error(parser, tok, "SyntaxError: await expression not allowed in function parameters");
                return;
            }
        }
    }

    if is_generator {
        for p: parameters {
            if node_contains_yield(p) {
                tok := Token.{ line = p.line, column = p.column, text = "yield" };
                report_parse_error(parser, tok, "SyntaxError: yield expression not allowed in function parameters");
                return;
            }
        }
    }

    if !body return;

    is_strict := false;

    if body.kind == .BLOCK_STATEMENT {
        block := cast(*Ast_Block_Statement) body;
        if block.body.count > 0 {
            first_stmt := block.body[0];
            if first_stmt.kind == .EXPRESSION_STATEMENT {
                expr_stmt := cast(*Ast_Expression_Statement) first_stmt;
                if expr_stmt.expression && expr_stmt.expression.kind == .LITERAL_STRING {
                    str_lit := cast(*Ast_Literal_String) expr_stmt.expression;
                    if str_lit.value == "use strict" {
                        is_strict = true;
                    }
                }
            }
        }
    }

    if is_strict {
        seen_names: Table(string, bool);
        seen_names.allocator = temp;

        for p: parameters {
            if !p continue;
            param_name := "";

            if p.kind == .IDENTIFIER {
                param_name = (cast(*Ast_Identifier) p).name;
            } else if p.kind == .SPREAD_ELEMENT {
                spread := cast(*Ast_Spread_Element) p;
                if spread.argument && spread.argument.kind == .IDENTIFIER {
                    param_name = (cast(*Ast_Identifier) spread.argument).name;
                }
            } else if p.kind == .ASSIGNMENT_EXPRESSION {
                assign_pat := cast(*Ast_Assignment_Expression) p;
                if assign_pat.left && assign_pat.left.kind == .IDENTIFIER {
                    param_name = (cast(*Ast_Identifier) assign_pat.left).name;
                }
            }

            if param_name.count > 0 {
                if param_name == "eval" || param_name == "arguments" {
                    tok := Token.{ line = p.line, column = p.column, text = param_name };
                    report_parse_error(parser, tok, tprint("SyntaxError: Parameter name '%' is not allowed in strict mode", param_name));
                    return;
                }

                if is_strict_future_reserved_word(param_name) {
                    tok := Token.{ line = p.line, column = p.column, text = param_name };
                    report_parse_error(parser, tok, tprint("SyntaxError: Reserved word '%' cannot be used as a parameter name in strict mode", param_name));
                    return;
                }

                if table_contains(*seen_names, param_name) {
                    tok := Token.{ line = p.line, column = p.column, text = param_name };
                    report_parse_error(parser, tok, tprint("SyntaxError: Duplicate parameter name '%' not allowed in strict mode", param_name));
                    return;
                }
                table_add(*seen_names, param_name, true);
            }
        }
    }
}

parse_return_statement :: (parser: *Parser) -> *Ast_Node {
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
            id := cast(*Ast_Identifier) left;
            if id.name == "eval" || id.name == "arguments" {
                report_parse_error(parser, Token.{ line = id.line, column = id.column, text = id.name }, tprint("SyntaxError: Cannot assign to '%' in strict mode", id.name));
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

        p := next_precedence;
        if token.text == "**" p -= 1;

        right := parse_binary(parser, p);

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
            arg := parse_unary(parser);
            if !arg {
                report_parse_error(parser, token, tprint("SyntaxError: Unexpected token '%' (PUNCTUATION)", token.text));
                return null;
            }
            node := New(Ast_Update_Expression);

            node.kind     = .UPDATE_EXPRESSION;
            node.line     = token.line;
            node.column   = token.column;
            node.op       = token.text;
            node.prefix   = true;
            node.argument = arg;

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
            arg := parse_expression(parser);
            if !arg {
                report_parse_error(parser, token, "SyntaxError: Expected expression after await");
                return null;
            }
            node := New(Ast_Yield_Expression);

            node.kind     = .AWAIT_EXPRESSION;
            node.line     = token.line;
            node.column   = token.column;
            node.argument = arg;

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

get_precedence :: (op: string) -> int {
    if op == "??"         return 1;
    if op == "||"         return 2;
    if op == "&&"         return 3;
    if op == "|"          return 4;
    if op == "^"          return 5;
    if op == "&"          return 6;
    if op == "=="         return 7;
    if op == "!="         return 7;
    if op == "==="        return 7;
    if op == "!=="        return 7;
    if op == "<"          return 8;
    if op == ">"          return 8;
    if op == "<="         return 8;
    if op == ">="         return 8;
    if op == "in"         return 8;
    if op == "instanceof" return 8;
    if op == "<<"         return 9;
    if op == ">>"         return 9;
    if op == ">>>"        return 9;
    if op == "+"          return 10;
    if op == "-"          return 10;
    if op == "*"          return 11;
    if op == "/"          return 11;
    if op == "%"          return 11;
    if op == "**"         return 12;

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

                        spread := new_node(parser, Ast_Spread_Element);

                        spread.kind     = .SPREAD_ELEMENT;
                        spread.argument = parse_assignment(parser);

                        array_add(*call.arguments, xx spread);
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
            slice := clean_text;
            slice.count -= 1;
            val, _ := parse_string_to_bigint(slice);
            node.value  = val;
            node.text   = token.text;
            return xx node;
        }

        node := New(Ast_Literal_Number);

        node.kind   = .LITERAL_NUMBER;
        node.line   = token.line;
        node.column = token.column;
        node.value  = parse_js_number_literal(clean_text);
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

            next := peek(parser);

            if next.type == .IDENTIFIER && next.text == "function" {
                func := parse_function_expression(parser, is_async = true);

                return xx func;
            } else if next.type == .IDENTIFIER || (next.type == .PUNCTUATION && next.text == "(") {
                is_arrow := false;

                if next.type == .IDENTIFIER {
                    t := parser.current;

                    while t < parser.tokens.count && (parser.tokens[t].type == .WHITESPACE || parser.tokens[t].type == .COMMENT) t += 1;

                    if t < parser.tokens.count && parser.tokens[t].text == "=>" is_arrow = true;
                } else {
                    depth := 1;
                    t     := parser.current + 1;

                    while t < parser.tokens.count && depth > 0 {
                        if      parser.tokens[t].text == "(" depth += 1;
                        else if parser.tokens[t].text == ")" depth -= 1;

                        t += 1;
                    }

                    if depth == 0 {
                        while t < parser.tokens.count && (parser.tokens[t].type == .WHITESPACE || parser.tokens[t].type == .COMMENT) t += 1;

                        if t < parser.tokens.count && parser.tokens[t].text == "=>" is_arrow = true;
                    }
                }

                if is_arrow {
                    node := new_node(parser, Ast_Arrow_Function_Expression);

                    node.kind     = .ARROW_FUNCTION_EXPRESSION;
                    node.is_async = true;

                    if next.type == .IDENTIFIER {
                        parameter_token := advance(parser);
                        parameter := create_identifier(parameter_token);

                        array_add(*node.parameters, xx parameter);
                    } else {
                        advance(parser);

                        if !check(parser, ")") {
                            while true {
                                if parser.has_error break;
                                param := parse_parameter_item(parser);
                                array_add(*node.parameters, param);
                                if param.kind == .SPREAD_ELEMENT break;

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
        t     := parser.current;

        while t < parser.tokens.count && depth > 0 {
            if      parser.tokens[t].text == "(" depth += 1;
            else if parser.tokens[t].text == ")" depth -= 1;

            t += 1;
        }

        if depth == 0 {
            while t < parser.tokens.count && (parser.tokens[t].type == .WHITESPACE || parser.tokens[t].type == .COMMENT) t += 1;

            if t < parser.tokens.count && parser.tokens[t].text == "=>" {
                node := new_node(parser, Ast_Arrow_Function_Expression);
                node.kind = .ARROW_FUNCTION_EXPRESSION;

                if !check(parser, ")") {
                    while true {
                        if parser.has_error break;
                        param := parse_parameter_item(parser);
                        array_add(*node.parameters, param);
                        if param.kind == .SPREAD_ELEMENT break;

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
            old_curr := parser.current;
            func_expr := parse_function_expression(parser);
            skip_whitespace_and_comments(parser);
            if check(parser, ")") {
                consume(parser, ")");
                return xx func_expr;
            }
            parser.current = old_curr;
        }

        expression := parse_expression(parser);

        skip_whitespace_and_comments(parser);
        while check(parser, ",") {
            match(parser, ",");
            skip_whitespace_and_comments(parser);
            expression = parse_assignment(parser);
            skip_whitespace_and_comments(parser);
        }

        consume(parser, ")");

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

                    spread := new_node(parser, Ast_Spread_Element);

                    spread.kind     = .SPREAD_ELEMENT;
                    spread.argument = parse_assignment(parser);

                    array_add(*node.elements, xx spread);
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

                    spread := new_node(parser, Ast_Spread_Element);

                    spread.kind     = .SPREAD_ELEMENT;
                    spread.argument = parse_assignment(parser);

                    property := Ast_Object_Property.{
                        flags = .SPREAD,
                        value = xx spread,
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
                            t := parser.current + 1;
                            bracket_depth := 0;
                            while t < parser.tokens.count {
                                if parser.tokens[t].text == "[" bracket_depth += 1;
                                else if parser.tokens[t].text == "]" {
                                    bracket_depth -= 1;
                                    if bracket_depth == 0 {
                                        t_next := t + 1;
                                        while t_next < parser.tokens.count && (parser.tokens[t_next].type == .WHITESPACE || parser.tokens[t_next].type == .COMMENT) {
                                            t_next += 1;
                                        }
                                        if t_next < parser.tokens.count && parser.tokens[t_next].text == "(" {
                                            is_async = true;
                                        }
                                        break;
                                    }
                                }
                                t += 1;
                            }
                        } else if next_token.type == .IDENTIFIER || next_token.type == .STRING || next_token.type == .NUMBER {
                            after_key := peek_non_whitespace(parser, 2);
                            if after_key.text == "(" {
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
                            t := parser.current + 1;
                            bracket_depth := 0;
                            while t < parser.tokens.count {
                                if parser.tokens[t].text == "[" bracket_depth += 1;
                                else if parser.tokens[t].text == "]" {
                                    bracket_depth -= 1;
                                    if bracket_depth == 0 {
                                        t_next := t + 1;
                                        while t_next < parser.tokens.count && (parser.tokens[t_next].type == .WHITESPACE || parser.tokens[t_next].type == .COMMENT) {
                                            t_next += 1;
                                        }
                                        if t_next < parser.tokens.count && parser.tokens[t_next].text == "(" {
                                            if first_token.text == "get" is_getter = true;
                                            else                         is_setter = true;
                                        }
                                        break;
                                    }
                                }
                                t += 1;
                            }
                        } else if next_token.type == .IDENTIFIER || next_token.type == .STRING || next_token.type == .NUMBER {
                            after_key := peek_non_whitespace(parser, 2);
                            if after_key.text == "(" {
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
                    key_expr: *Ast_Node = null;
                    key_text: string;

                    if key_token.text == "[" {
                        is_computed = true;
                        advance(parser); // consume [
                        skip_whitespace_and_comments(parser);
                        key_expr = parse_expression(parser);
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

                    if is_getter || is_setter {
                        consume(parser, "(");
                        func := new_node(parser, Ast_Function_Expression);
                        func.kind = .FUNCTION_EXPRESSION;

                        if is_setter {
                            skip_whitespace_and_comments(parser);
                            param_token := consume(parser, .IDENTIFIER);
                            parameter := create_identifier(param_token);
                            array_add(*func.parameters, xx parameter);
                        }

                        skip_whitespace_and_comments(parser);
                        consume(parser, ")");
                        skip_whitespace_and_comments(parser);
                        func.body = parse_block_statement(parser);

                        value = xx func;
                    } else if match(parser, ":") {
                        if is_generator || is_async {
                            report_parse_error(parser, key_token, "Unexpected ':' after generator or async modifier");
                            break;
                        }

                        skip_whitespace_and_comments(parser);

                        value = parse_expression(parser);
                    } else if match(parser, "(") {
                        func := new_node(parser, Ast_Function_Expression);
                        func.kind = .FUNCTION_EXPRESSION;
                        func.is_async = is_async;
                        func.is_generator = is_generator;

                        if !check(parser, ")") {
                            while true {
                                if parser.has_error break;
                                param := parse_parameter_item(parser);
                                array_add(*func.parameters, param);
                                if param.kind == .SPREAD_ELEMENT break;

                                skip_whitespace_and_comments(parser);
                                if !match(parser, ",") break;
                                skip_whitespace_and_comments(parser);
                                if check(parser, ")") break;
                            }
                        }

                        consume(parser, ")");
                        skip_whitespace_and_comments(parser);
                        func.body = parse_block_statement(parser);
                        validate_function_parameters(parser, func.parameters, xx func.body, func.is_async, func.is_generator);

                        value = xx func;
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

                            assign := new_node(parser, Ast_Assignment_Expression);
                            assign.kind = .ASSIGNMENT_EXPRESSION;
                            assign.line = identifier.line;
                            assign.column = identifier.column;
                            assign.op = "=";
                            assign.left = xx identifier;
                            assign.right = right;

                            value = xx assign;
                        } else {
                            value = xx identifier;
                        }
                    }

                    property_flags: Ast_Object_Property_Flags = 0;
                    if is_computed property_flags |= .COMPUTED;
                    if is_getter   property_flags |= .GETTER;
                    if is_setter   property_flags |= .SETTER;

                    property := Ast_Object_Property.{
                        key      = key_text,
                        key_expr = key_expr,
                        value    = value,
                        flags    = property_flags,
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
            param := parse_parameter_item(parser);
            array_add(*node.parameters, param);
            if param.kind == .SPREAD_ELEMENT break;

            skip_whitespace_and_comments(parser);
            if !match(parser, ",") break;
            skip_whitespace_and_comments(parser);
            if check(parser, ")") break;
        }
    }

    consume(parser, ")");

    skip_whitespace_and_comments(parser);

    node.body = parse_block_statement(parser);
    validate_function_parameters(parser, node.parameters, xx node.body, node.is_async, node.is_generator);

    return node;
}

parse_arrow_body :: (parser: *Parser) -> *Ast_Node {
    skip_whitespace_and_comments(parser);

    if check(parser, "{") {
        return xx parse_block_statement(parser);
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
    t := parser.current;
    non_ws_count := 0;
    while t < parser.tokens.count {
        if parser.tokens[t].type != .WHITESPACE && parser.tokens[t].type != .COMMENT {
            if non_ws_count == offset return parser.tokens[t];
            non_ws_count += 1;
        }
        t += 1;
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

Parser :: struct {
    code:    string;
    tokens:  [] Token;
    current: int;

    last_token_line: int;

    has_error: bool;
    error_message: string;

    allow_in: bool = true;
    is_strict: bool = false;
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

    node.body = parse_class_body(parser);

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

    node.body = parse_class_body(parser);

    return node;
}

parse_class_body :: (parser: *Parser) -> *Ast_Class_Body {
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

        method := parse_method_definition(parser);
        array_add(*node.body, method);

        skip_whitespace_and_comments(parser);
    }

    consume(parser, "}");

    return node;
}

parse_method_definition :: (parser: *Parser) -> *Ast_Method_Definition {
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
            str := new_node(parser, Ast_Literal_String);
            str.kind = .LITERAL_STRING;
            str.value = unescape_string(slice(literal_token.text, 1, literal_token.text.count - 2));
            node.key = xx str;
        } else if token.type == .NUMBER {
            literal_token := advance(parser);
            num := new_node(parser, Ast_Literal_Number);
            num.kind = .LITERAL_NUMBER;
            num.value = parse_js_number_literal(literal_token.text);
            node.key = xx num;
        } else {
            report_parse_error(parser, token, "Expected identifier, string, number, or '[' for class method name, but got % (%)", token.type, token.text);
        }
    }

    skip_whitespace_and_comments(parser);

    func := new_node(parser, Ast_Function_Expression);
    func.kind = .FUNCTION_EXPRESSION;
    func.is_async = is_async;
    func.is_generator = is_generator;

    consume(parser, "(");

    if !check(parser, ")") {
        while true {
            if parser.has_error break;
            param := parse_parameter_item(parser);
            array_add(*func.parameters, param);
            if param.kind == .SPREAD_ELEMENT break;

            skip_whitespace_and_comments(parser);
            if !match(parser, ",") break;
            skip_whitespace_and_comments(parser);
            if check(parser, ")") break;
        }
    }

    consume(parser, ")");
    skip_whitespace_and_comments(parser);

    func.body = parse_block_statement(parser);
    validate_function_parameters(parser, func.parameters, xx func.body, func.is_async, func.is_generator);
    node.value = xx func;

    return node;
}

report_parse_error :: (parser: *Parser, token: Token, message: string, args: ..Any) {
    if parser.has_error return;
    parser.has_error = true;

    builder: String_Builder;
    builder.allocator = temp;

    print_to_builder(*builder, "Unknown JavaScript: Parse Error at line %, column %: ", token.line, token.column);
    print_to_builder(*builder, message, ..args);
    print_to_builder(*builder, "\n\n");

    line      := token.line;
    column    := token.column;
    error_ptr := token.text.data;
    code      := parser.code;

    if !error_ptr || error_ptr < code.data || error_ptr > code.data + code.count {
        error_ptr = ifx code.count > 0 then code.data else null;
    }

    if !error_ptr {
        parser.error_message = builder_to_string(*builder);
        return;
    }

    line_start := error_ptr;
    while line_start > code.data && (line_start - 1).* != "\n" {
        line_start -= 1;
    }

    line_end := error_ptr;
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

unescape_string :: (s: string) -> string {
    if !contains(s, "\\") return copy_string(s);

    builder: String_Builder;

    i := 0;

    while i < s.count {
        if s[i] == #char "\\" && i + 1 < s.count {
            i += 1;
            c := s[i];
            if c == {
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
                    if i + 2 < s.count {
                        hex_digit_1 := hex_value(s[i+1]);
                        hex_digit_2 := hex_value(s[i+2]);
                        if hex_digit_1 >= 0 && hex_digit_2 >= 0 {
                            byte_value := cast(u8) ((hex_digit_1 << 4) | hex_digit_2);
                            append(*builder, byte_value);
                            i += 2;
                        } else {
                            append(*builder, c);
                        }
                    } else {
                        append(*builder, c);
                    }
                case #char "u";
                    if i + 5 < s.count && s[i+1] == #char "{" {
                        end_index := i + 2;
                        code_point_value: u32 = 0;
                        valid := true;
                        while end_index < s.count && s[end_index] != #char "}" {
                            hex_char_value := hex_value(s[end_index]);
                            if hex_char_value < 0 { valid = false; break; }
                            code_point_value = (code_point_value << 4) | cast(u32) hex_char_value;
                            end_index += 1;
                        }
                        if valid && end_index < s.count && s[end_index] == #char "}" {
                            append_utf8_cp_builder(*builder, code_point_value);
                            i = end_index;
                        } else {
                            append(*builder, c);
                        }
                    } else if i + 4 < s.count {
                        hex_digit_1 := hex_value(s[i+1]);
                        hex_digit_2 := hex_value(s[i+2]);
                        hex_digit_3 := hex_value(s[i+3]);
                        hex_digit_4 := hex_value(s[i+4]);
                        if hex_digit_1 >= 0 && hex_digit_2 >= 0 && hex_digit_3 >= 0 && hex_digit_4 >= 0 {
                            code_point_value := cast(u32) ((hex_digit_1 << 12) | (hex_digit_2 << 8) | (hex_digit_3 << 4) | hex_digit_4);
                            append_utf8_cp_builder(*builder, code_point_value);
                            i += 4;
                        } else {
                            append(*builder, c);
                        }
                    } else {
                        append(*builder, c);
                    }
                case; append(*builder, c);
            }
        } else {
            append(*builder, s[i]);
        }

        i += 1;
    }

    return builder_to_string(*builder);
}

#scope_file

hex_value :: (c: u8) -> int {
    if c >= #char "0" && c <= #char "9" return c - #char "0";
    if c >= #char "a" && c <= #char "f" return c - #char "a" + 10;
    if c >= #char "A" && c <= #char "F" return c - #char "A" + 10;
    return -1;
}

append_utf8_cp_builder :: (builder: *String_Builder, cp: u32) {
    if cp < 0x80 {
        append(builder, cast(u8) cp);
    } else if cp < 0x800 {
        append(builder, cast(u8) (0xC0 | (cp >> 6)));
        append(builder, cast(u8) (0x80 | (cp & 0x3F)));
    } else if cp < 0x10000 {
        append(builder, cast(u8) (0xE0 | (cp >> 12)));
        append(builder, cast(u8) (0x80 | ((cp >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (cp & 0x3F)));
    } else {
        append(builder, cast(u8) (0xF0 | (cp >> 18)));
        append(builder, cast(u8) (0x80 | ((cp >> 12) & 0x3F)));
        append(builder, cast(u8) (0x80 | ((cp >> 6) & 0x3F)));
        append(builder, cast(u8) (0x80 | (cp & 0x3F)));
    }
}

#scope_export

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
    LABELED_STATEMENT;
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
    value: s64;
    text:  string;
}

Ast_Literal_String :: struct {
    using #as base: Ast_Node;

    value: string;
}

Ast_Literal_RegExp :: struct {
    using #as base: Ast_Node;

    pattern: string;
    flags: string;
}

Ast_Identifier :: struct {
    using base: Ast_Node;

    name: string;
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
}

Ast_Object_Property :: struct {
    key:      string;
    key_expr: *Ast_Node;
    value:    *Ast_Node;
    flags:    Ast_Object_Property_Flags;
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

    is_generator: bool;
    is_async:     bool;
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

decode_utf8_char :: (s: string, index: int) -> codepoint: u32, len: int {
    if index >= s.count return 0, 0;
    b0 := s[index];
    if b0 < 0x80 {
        return cast(u32) b0, 1;
    } else if (b0 & 0xE0) == 0xC0 {
        if index + 1 >= s.count return 0, 1;
        b1 := s[index + 1];
        b0_32: u32 = b0 & 0x1F;
        b1_32: u32 = b1 & 0x3F;
        cp := (b0_32 << 6) | b1_32;
        return cp, 2;
    } else if (b0 & 0xF0) == 0xE0 {
        if index + 2 >= s.count return 0, 1;
        b1 := s[index + 1];
        b2 := s[index + 2];
        b0_32: u32 = b0 & 0x0F;
        b1_32: u32 = b1 & 0x3F;
        b2_32: u32 = b2 & 0x3F;
        cp := (b0_32 << 12) | (b1_32 << 6) | b2_32;
        return cp, 3;
    } else if (b0 & 0xF8) == 0xF0 {
        if index + 3 >= s.count return 0, 1;
        b1 := s[index + 1];
        b2 := s[index + 2];
        b3 := s[index + 3];
        b0_32: u32 = b0 & 0x07;
        b1_32: u32 = b1 & 0x3F;
        b2_32: u32 = b2 & 0x3F;
        b3_32: u32 = b3 & 0x3F;
        cp := (b0_32 << 18) | (b1_32 << 12) | (b2_32 << 6) | b3_32;
        return cp, 4;
    }
    return 0, 1;
}

is_ecma_whitespace_or_line_terminator :: (cp: u32) -> bool {
    if cp == 0x0009 || cp == 0x000A || cp == 0x000B || cp == 0x000C || cp == 0x000D || cp == 0x0020 {
        return true;
    }
    if cp == 0x00A0 || cp == 0x1680 || cp == 0x2028 || cp == 0x2029 || cp == 0x202F || cp == 0x205F || cp == 0x3000 || cp == 0xFEFF {
        return true;
    }
    if cp >= 0x2000 && cp <= 0x200A {
        return true;
    }
    return false;
}

trim_ecma_whitespace :: (s: string) -> string {
    start := 0;
    while start < s.count {
        cp, len := decode_utf8_char(s, start);
        if is_ecma_whitespace_or_line_terminator(cp) {
            start += len;
        } else {
            break;
        }
    }

    last_non_ws := start;
    idx := start;
    while idx < s.count {
        cp, len := decode_utf8_char(s, idx);
        if !is_ecma_whitespace_or_line_terminator(cp) {
            last_non_ws = idx + len;
        }
        idx += len;
    }

    if start >= last_non_ws return "";
    return slice(s, start, last_non_ws - start);
}

trim_left_ecma_whitespace :: (s: string) -> string {
    start := 0;
    while start < s.count {
        cp, len := decode_utf8_char(s, start);
        if is_ecma_whitespace_or_line_terminator(cp) {
            start += len;
        } else {
            break;
        }
    }
    if start >= s.count return "";
    return slice(s, start, s.count - start);
}

trim_right_ecma_whitespace :: (s: string) -> string {
    last_non_ws := 0;
    idx := 0;
    while idx < s.count {
        cp, len := decode_utf8_char(s, idx);
        if !is_ecma_whitespace_or_line_terminator(cp) {
            last_non_ws = idx + len;
        }
        idx += len;
    }
    if last_non_ws == 0 return "";
    return slice(s, 0, last_non_ws);
}

strip_underscores :: (text: string) -> string {
    if find_index_from_left(text, #char "_") == -1 return text;
    buf := cast(*u8) talloc(text.count);
    n := 0;
    for i: 0..text.count-1 {
        if text[i] != #char "_" {
            buf[n] = text[i];
            n += 1;
        }
    }
    s: string;
    s.data = buf;
    s.count = n;
    return s;
}

parse_js_number_literal :: (text: string) -> float64 {
    s := trim_ecma_whitespace(text);
    if !s return 0.0;
    if s == "Infinity" || s == "+Infinity" return positive_infinity_value;
    if s == "-Infinity" return negative_infinity_value;

    if starts_with(s, "0x") || starts_with(s, "0X") {
        val: u64 = 0;
        if s.count <= 2 return not_a_number_value;
        for i: 2..s.count-1 {
            c := s[i];
            digit: u64 = 0;
            if c >= #char "0" && c <= #char "9" digit = cast(u64) (c - #char "0");
            else if c >= #char "a" && c <= #char "f" digit = cast(u64) (c - #char "a" + 10);
            else if c >= #char "A" && c <= #char "F" digit = cast(u64) (c - #char "A" + 10);
            else return not_a_number_value;
            val = (val << 4) | digit;
        }
        return cast(float64) val;
    } else if starts_with(s, "0b") || starts_with(s, "0B") {
        val: u64 = 0;
        if s.count <= 2 return not_a_number_value;
        for i: 2..s.count-1 {
            c := s[i];
            if c == #char "0" || c == #char "1" {
                val = (val << 1) | cast(u64) (c - #char "0");
            } else return not_a_number_value;
        }
        return cast(float64) val;
    } else if starts_with(s, "0o") || starts_with(s, "0O") {
        val: u64 = 0;
        if s.count <= 2 return not_a_number_value;
        for i: 2..s.count-1 {
            c := s[i];
            if c >= #char "0" && c <= #char "7" {
                val = (val << 3) | cast(u64) (c - #char "0");
            } else return not_a_number_value;
        }
        return cast(float64) val;
    }

    strtod :: (nptr: *u8, endptr: **u8) -> float64 #c_call #foreign libc;

    c_str := temp_c_string(s);
    endptr: *u8;
    res := strtod(c_str, *endptr);
    rem := to_string(endptr);
    if trim_ecma_whitespace(rem).count > 0 return not_a_number_value;
    return res;
}