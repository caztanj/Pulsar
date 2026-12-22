tokenize :: (code: string) -> error: bool, error_message: string, [] Token {
    tokens: [..] Token;

    cursor := code.data;
    end_pointer := cursor + code.count;

    line   := 1;
    column := 1;

    brace_stack: [..] Brace_Type;
    brace_stack.allocator = temp;

    is_in_template_string := false;

    while cursor < end_pointer {
        start_line   := line;
        start_column := column;

        if is_in_template_string {
            start_pointer := cursor;

            while cursor < end_pointer {
                if cursor.* == "`" {
                    if cursor > start_pointer {
                        add_token(*tokens, .TEMPLATE_PART, start_pointer, cursor - start_pointer, start_line, start_column);
                    }

                    add_token(*tokens, .PUNCTUATION, cursor, 1, line, column);

                    cursor += 1;
                    column += 1;

                    is_in_template_string = false;

                    break;
                } else if cursor.* == "$" && cursor + 1 < end_pointer && (cursor + 1).* == "{" {
                    if cursor > start_pointer {
                        add_token(*tokens, .TEMPLATE_PART, start_pointer, cursor - start_pointer, start_line, start_column);
                    }

                    add_token(*tokens, .PUNCTUATION, cursor, 2, line, column);

                    cursor += 2;
                    column += 2;

                    is_in_template_string = false;

                    array_add(*brace_stack, .TEMPLATE_STRING);

                    break;
                } else if cursor.* == "\\" && cursor + 1 < end_pointer {
                    is_escaped_line_terminator, escaped_line_terminator_length := is_line_terminator(cursor + 1, end_pointer);
                    if is_escaped_line_terminator {
                        if (cursor + 1).* == #char "\r" && cursor + 2 < end_pointer && (cursor + 2).* == #char "\n" {
                            cursor += 3;
                        } else {
                            cursor += 1 + escaped_line_terminator_length;
                        }
                        line  += 1;
                        column = 1;
                    } else {
                        column += 2;
                        cursor += 2;
                    }
                } else {
                    is_template_line_terminator, template_line_terminator_length := is_line_terminator(cursor, end_pointer);
                    if is_template_line_terminator {
                        if cursor.* == #char "\r" && cursor + 1 < end_pointer && (cursor + 1).* == #char "\n" {
                            cursor += 2;
                        } else {
                            cursor += template_line_terminator_length;
                        }
                        line  += 1;
                        column = 1;
                    } else {
                        column += 1;
                        cursor += 1;
                    }
                }
            }

            continue;
        }

        if cursor == code.data && cursor + 1 < end_pointer && cursor.* == #char "#" && (cursor + 1).* == #char "!" {
            start_pointer := cursor;

            cursor += 2;
            column += 2;

            while cursor < end_pointer {
                is_line_terminator_character, _ := is_line_terminator(cursor, end_pointer);
                if is_line_terminator_character break;
                cursor += 1;
                column += 1;
            }

            add_token(*tokens, .COMMENT, start_pointer, cursor - start_pointer, start_line, start_column);

            continue;
        }

        if cursor.* == "/" {
            if cursor + 1 < end_pointer && (cursor + 1).* == "/" {
                start_pointer := cursor;

                cursor += 2;
                column += 2;

                while cursor < end_pointer {
                    is_line_terminator_character, _ := is_line_terminator(cursor, end_pointer);
                    if is_line_terminator_character break;
                    cursor += 1;
                    column += 1;
                }

                add_token(*tokens, .COMMENT, start_pointer, cursor - start_pointer, start_line, start_column);

                continue;
            } else if cursor + 1 < end_pointer && (cursor + 1).* == "*" {
                start_pointer := cursor;

                cursor += 2;
                column += 2;

                while cursor < end_pointer {
                    if cursor.* == "*" && cursor + 1 < end_pointer && (cursor + 1).* == "/" {
                        cursor += 2;
                        column += 2;

                        break;
                    }

                    is_multiline_comment_line_terminator, multiline_comment_line_terminator_length := is_line_terminator(cursor, end_pointer);
                    if is_multiline_comment_line_terminator {
                        if cursor.* == #char "\r" && cursor + 1 < end_pointer && (cursor + 1).* == #char "\n" {
                            cursor += 2;
                        } else {
                            cursor += multiline_comment_line_terminator_length;
                        }
                        line  += 1;
                        column = 1;
                    } else {
                        column += 1;
                        cursor += 1;
                    }
                }

                add_token(*tokens, .COMMENT, start_pointer, cursor - start_pointer, start_line, start_column);

                continue;
            }
        }

        if is_digit(cursor.*) || (cursor.* == #char "." && cursor + 1 < end_pointer && is_digit((cursor + 1).*)) {
            start_pointer := cursor;

            while cursor < end_pointer {
                character := cursor.*;
                if character == #char "n" {
                    cursor += 1;
                    column += 1;
                    break;
                } else if is_alnum(character) || character == #char "." || character == #char "_" {
                    cursor += 1;
                    column += 1;
                } else if (character == #char "-" || character == #char "+") && cursor > start_pointer && ((cursor-1).* == #char "e" || (cursor-1).* == #char "E") {
                    cursor += 1;
                    column += 1;
                } else {
                    break;
                }
            }

            add_token(*tokens, .NUMBER, start_pointer, cursor - start_pointer, start_line, start_column);

            continue;
        }

        if is_alpha(cursor.*) || cursor.* == "_" || cursor.* == "$" || (cursor.* == "#" && cursor + 1 < end_pointer && (is_alpha((cursor + 1).*) || (cursor + 1).* == "_" || (cursor + 1).* == "$")) {
            start_pointer := cursor;

            cursor += 1;
            column += 1;

            while cursor < end_pointer && (is_alnum(cursor.*) || cursor.* == "_" || cursor.* == "$") {
                cursor += 1;
                column += 1;
            }

            add_token(*tokens, .IDENTIFIER, start_pointer, cursor - start_pointer, start_line, start_column);

            continue;
        }

        if cursor.* == "\"" || cursor.* == "'" {
            quote   := cursor.*;
            start_pointer := cursor;

            cursor += 1;
            column += 1;

            while cursor < end_pointer && cursor.* != quote {
                if cursor.* == "\\" && cursor + 1 < end_pointer {
                    if (cursor + 1).* == "\n" {
                        line  += 1;
                        column = 1;
                    } else {
                        column += 2;
                    }

                    cursor += 2;
                } else {
                    if cursor.* == "\n" {
                        line  += 1;
                        column = 1;
                    } else {
                        column += 1;
                    }

                    cursor += 1;
                }
            }

            if cursor < end_pointer {
                cursor += 1;
                column += 1;
            }

            add_token(*tokens, .STRING, start_pointer, cursor - start_pointer, start_line, start_column);

            continue;
        }

        if cursor.* == "`" {
            add_token(*tokens, .PUNCTUATION, cursor, 1, start_line, start_column);

            cursor += 1;
            column += 1;

            is_in_template_string = true;

            continue;
        }

        is_whitespace_line_terminator, _ := is_line_terminator(cursor, end_pointer);
        is_whitespace_character, _ := is_whitespace(cursor, end_pointer);
        if is_whitespace_character || is_whitespace_line_terminator {
            start_pointer := cursor;

            while cursor < end_pointer {
                is_whitespace_line_terminator, whitespace_line_terminator_length := is_line_terminator(cursor, end_pointer);
                if is_whitespace_line_terminator {
                    if cursor.* == #char "\r" && cursor + 1 < end_pointer && (cursor + 1).* == #char "\n" {
                        cursor += 2;
                    } else {
                        cursor += whitespace_line_terminator_length;
                    }
                    line  += 1;
                    column = 1;
                } else {
                    is_loop_whitespace_character, whitespace_length := is_whitespace(cursor, end_pointer);
                    if is_loop_whitespace_character {
                        column += 1;
                        cursor += whitespace_length;
                    } else {
                        break;
                    }
                }
            }

            add_token(*tokens, .WHITESPACE, start_pointer, cursor - start_pointer, start_line, start_column);

            continue;
        }

        if cursor.* == "/" && cursor + 1 < end_pointer && (cursor + 1).* != "*" && (cursor + 1).* != "/" {
            is_regexp := false;

            last_meaningful_token: *Token = null;
            for < token_index: 0 .. tokens.count - 1 {
                if tokens[token_index].type != .WHITESPACE && tokens[token_index].type != .COMMENT {
                    last_meaningful_token = *tokens[token_index];
                    break;
                }
            }

            if !last_meaningful_token {
                is_regexp = true;
            } else {
                if last_meaningful_token.type == .OPERATOR {
                    is_regexp = true;
                } else if last_meaningful_token.type == .PUNCTUATION {
                    meaningful_text := last_meaningful_token.text;
                    if meaningful_text == "(" || meaningful_text == "{" || meaningful_text == "[" || meaningful_text == ";" || meaningful_text == "," || meaningful_text == ":" || meaningful_text == "?" {
                        is_regexp = true;
                    }
                } else if last_meaningful_token.type == .IDENTIFIER {
                    text := last_meaningful_token.text;
                    if text == "return" || text == "throw" || text == "yield" || text == "typeof" || text == "case" || text == "do" || text == "else" || text == "in" || text == "instanceof" || text == "new" || text == "delete" || text == "void" || text == "await" {
                        is_regexp = true;
                    }
                }
            }

            if is_regexp {
                start_pointer := cursor;
                cursor += 1;
                column += 1;

                while cursor < end_pointer && cursor.* != "/" {
                    if cursor.* == "\\" && cursor + 1 < end_pointer {
                        cursor += 2;
                        column += 2;
                    } else if cursor.* == "\n" {
                        break;
                    } else {
                        cursor += 1;
                        column += 1;
                    }
                }

                if cursor < end_pointer && cursor.* == "/" {
                    cursor += 1;
                    column += 1;

                    while cursor < end_pointer && is_alpha(cursor.*) {
                        cursor += 1;
                        column += 1;
                    }

                    add_token(*tokens, .REGEXP, start_pointer, cursor - start_pointer, start_line, start_column);
                    continue;
                } else {
                    cursor = start_pointer;
                    column = start_column;
                }
            }
        }

        if cursor.* == "=" || cursor.* == "+" || cursor.* == "-" || cursor.* == "*" || cursor.* == "/" || cursor.* == "!" || cursor.* == "<" || cursor.* == ">" || cursor.* == "&" || cursor.* == "|" || cursor.* == "^" || cursor.* == "%" || cursor.* == "?" {
            start_pointer := cursor;

            cursor += 1;
            column += 1;

            while cursor < end_pointer && (cursor.* == "=" || cursor.* == "+" || cursor.* == "-" || cursor.* == "*" || cursor.* == "&" || cursor.* == "|" || cursor.* == ">" || cursor.* == "<" || cursor.* == "?") {
                next_text := string.{
                    data  = start_pointer,
                    count = cursor - start_pointer + 1,
                };

                if next_text == "==" || next_text == "===" || next_text == "!=" || next_text == "!==" || next_text == "<=" || next_text == ">=" || next_text == "++" || next_text == "--" || next_text == "&&" || next_text == "||" || next_text == "=>" || next_text == "<<" || next_text == ">>" || next_text == ">>>" || next_text == "+=" || next_text == "-=" || next_text == "*=" || next_text == "/=" || next_text == "%=" || next_text == "**" || next_text == "**=" || next_text == "??" || next_text == "??=" || next_text == "<<=" || next_text == ">>=" || next_text == ">>>=" || next_text == "&=" || next_text == "|=" || next_text == "^=" || next_text == "&&=" || next_text == "||=" {
                    cursor += 1;
                    column += 1;
                } else {
                    break;
                }
            }

            add_token(*tokens, .OPERATOR, start_pointer, cursor - start_pointer, start_line, start_column);

            continue;
        }

        if cursor.* == "." {
            if cursor + 1 < end_pointer && (cursor + 1).* == "." && cursor + 2 < end_pointer && (cursor + 2).* == "." {
                add_token(*tokens, .PUNCTUATION, cursor, 3, start_line, start_column);

                cursor += 3;
                column += 3;

                continue;
            }
        }

        if is_punctuation(cursor.*) {
            if cursor.* == "{" {
                array_add(*brace_stack, .NORMAL);
            } else if cursor.* == "}" {
                if brace_stack.count > 0 {
                    brace_type := pop(*brace_stack);

                    if brace_type == .TEMPLATE_STRING {
                        add_token(*tokens, .PUNCTUATION, cursor, 1, start_line, start_column);

                        cursor += 1;
                        column += 1;

                        is_in_template_string = true;

                        continue;
                    }
                }
            }

            add_token(*tokens, .PUNCTUATION, cursor, 1, start_line, start_column);

            cursor += 1;
            column += 1;

            continue;
        }

        error_message := report_tokenization_error(code, cursor, line, column);

        return true, error_message, .[];
    }

    return false, "", tokens;
}

Token_Type :: enum {
    IDENTIFIER;
    NUMBER;
    STRING;
    REGEXP;
    OPERATOR;
    PUNCTUATION;
    WHITESPACE;
    COMMENT;
    TEMPLATE_PART;
    EOF;
}

Token :: struct {
    type:   Token_Type;
    text:   string;
    line:   int;
    column: int;
}

#scope_file

add_token :: inline (tokens: *[..] Token, type: Token_Type, data: *u8, length: int, line: int, column: int) {
    token := Token.{
        type       = type,
        text.data  = data,
        text.count = length,
        line       = line,
        column     = column,
    };

    array_add(tokens, token);
}

is_whitespace :: inline (pointer: *u8, end_pointer: *u8) -> is_whitespace_character: bool, bytes_count: int {
    if pointer >= end_pointer return false, 0;
    character := pointer.*;
    if character == #char " " || character == #char "\t" || character == 0x0B || character == 0x0C return true, 1;
    if character == 0xC2 && pointer + 1 < end_pointer && (pointer + 1).* == 0xA0 return true, 2;
    if pointer + 2 < end_pointer {
        second := (pointer + 1).*;
        third := (pointer + 2).*;
        if character == 0xE1 && second == 0x9A && third == 0x80 return true, 3;
        if character == 0xE2 {
            if second == 0x80 && ((third >= 0x80 && third <= 0x8A) || third == 0xAF) return true, 3;
            if second == 0x81 && third == 0x9F return true, 3;
        }
        if character == 0xE3 && second == 0x80 && third == 0x80 return true, 3;
        if character == 0xEF && second == 0xBB && third == 0xBF return true, 3;
    }
    return false, 0;
}

is_line_terminator :: inline (pointer: *u8, end_pointer: *u8) -> is_line_terminator_character: bool, bytes_count: int {
    if pointer >= end_pointer return false, 0;
    character := pointer.*;
    if character == #char "\n" || character == #char "\r" return true, 1;
    if character == 0xE2 && pointer + 2 < end_pointer && (pointer + 1).* == 0x80 && ((pointer + 2).* == 0xA8 || (pointer + 2).* == 0xA9) return true, 3;
    return false, 0;
}

report_tokenization_error :: (code: string, pointer: *u8, line: int, column: int) -> string {
    builder: String_Builder;
    builder.allocator = temp;
    print_to_builder(*builder, "Unknown JavaScript: Tokenization Error at line %, column %: Unknown character '%'\n\n", line, column, pointer.*);

    line_start_pointer := pointer;
    while line_start_pointer > code.data && (line_start_pointer - 1).* != "\n" {
        line_start_pointer -= 1;
    }

    line_end_pointer := pointer;
    while line_end_pointer < code.data + code.count && line_end_pointer.* != "\n" {
        line_end_pointer += 1;
    }

    previous_line_start_pointer: *u8;
    previous_line_end_pointer:   *u8;

    if line_start_pointer > code.data {
        previous_line_end_pointer = line_start_pointer - 1;
        previous_line_start_pointer = previous_line_end_pointer;

        while previous_line_start_pointer > code.data && (previous_line_start_pointer - 1).* != "\n" {
            previous_line_start_pointer -= 1;
        }
    }

    next_line_start_pointer: *u8;
    next_line_end_pointer:   *u8;

    if line_end_pointer < code.data + code.count {
        next_line_start_pointer = line_end_pointer + 1;
        next_line_end_pointer   = next_line_start_pointer;

        while next_line_end_pointer < code.data + code.count && next_line_end_pointer.* != "\n" {
            next_line_end_pointer += 1;
        }
    }

    if previous_line_start_pointer {
        text := string.{
            data  = previous_line_start_pointer,
            count = previous_line_end_pointer - previous_line_start_pointer,
        };

        print_to_builder(*builder, "%: %\n", line - 1, text);
    }

    {
        text := string.{
            data  = line_start_pointer,
            count = line_end_pointer - line_start_pointer,
        };

        print_to_builder(*builder, "%: %\n", line, text);
    }

    prefix_length  := 0;
    temporary_line := line;

    if temporary_line == 0 prefix_length = 1;
    else while temporary_line > 0 { temporary_line /= 10; prefix_length += 1; }

    prefix_length += 2;

    for 1..prefix_length + column - 1 print_to_builder(*builder, " ");

    if next_line_start_pointer {
        text := string.{
            data  = next_line_start_pointer,
            count = next_line_end_pointer - next_line_start_pointer,
        };

        print_to_builder(*builder, "%: %\n", line + 1, text);
    }

    print_to_builder(*builder, "\n");

    return builder_to_string(*builder);
}

is_punctuation :: (character: u8) -> bool #expand {
    return character == #char "(" || character == #char ")" || character == #char "{" || character == #char "}" ||
           character == #char "[" || character == #char "]" || character == #char ";" || character == #char "," ||
           character == #char "." || character == #char ":" || character == #char "?";
}

Brace_Type :: enum {
    NORMAL;
    TEMPLATE_STRING;
}
