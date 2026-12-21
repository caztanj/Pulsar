#scope_module

compile_bytecode_program :: (root: *Expression_Node, capture_count: int, reversed: bool, allocator: Allocator) -> Bytecode_Program {
    compiler: Bytecode_Compiler;
    compiler.allocator = allocator;
    compiler.instructions.allocator = allocator;
    compiler.bitmaps.allocator = allocator;
    compiler.codepoint_ranges.allocator = allocator;
    compiler.literal_bytes.allocator = allocator;
    compiler.subprograms.allocator = allocator;
    compiler.reversed = reversed;

    emit_node(*compiler, root);
    emit_instruction(*compiler, .MATCH, 0, 0, 0);

    program: Bytecode_Program;
    program.instructions = compiler.instructions;
    program.bitmaps = compiler.bitmaps;
    program.codepoint_ranges = compiler.codepoint_ranges;
    program.literal_bytes = compiler.literal_bytes;
    program.subprograms = compiler.subprograms;
    program.capture_count = capture_count;
    program.reversed = reversed;
    return program;
}

execute_bounded_backtracker :: (matcher: *RegExp_Matcher, program: *Bytecode_Program, input: string, slice_start: int, slice_end: int, anchored: bool, captures: [] RegExp_Span) -> bool #no_abc {
    slice_length := slice_end - slice_start;
    instruction_count := program.instructions.count;
    position_count := slice_length + 1;
    total_bits := instruction_count * position_count;
    word_count := (total_bits + 63) >> 6;

    ensure_word_capacity(*matcher.visited_bits, word_count);
    memset(matcher.visited_bits.data, 0, word_count * size_of(u64));

    if anchored {
        return run_bounded_backtracker_from(matcher, program, input, slice_start, slice_end, slice_start, position_count, captures);
    }

    start_index := slice_start;
    while start_index <= slice_end {
        if run_bounded_backtracker_from(matcher, program, input, slice_start, slice_end, start_index, position_count, captures) {
            return true;
        }
        start_index += 1;
    }
    return false;
}

execute_pike_virtual_machine :: (matcher: *RegExp_Matcher, program: *Bytecode_Program, input: string, slice_start: int, slice_end: int, anchored: bool, captures: [] RegExp_Span) -> bool #no_abc {
    instruction_count := program.instructions.count;
    slot_count := captures.count;

    ensure_pike_capacity(matcher, instruction_count, slot_count);
    reset_captures(captures);

    current_threads := *matcher.pike_current_threads;
    next_threads := *matcher.pike_next_threads;
    current_threads.count = 0;
    next_threads.count = 0;

    matched := false;
    best_captures := NewArray(slot_count, RegExp_Span,, temp);
    reset_captures(best_captures);

    input_index := slice_start;
    while input_index <= slice_end {
        if !matched && (!anchored || input_index == slice_start) {
            scratch_captures := allocate_pike_captures(matcher, slot_count);
            reset_captures(scratch_captures);
            if slot_count > 0 {
                scratch_captures[0].start = input_index;
                scratch_captures[0].matched = true;
            }
            matcher.pike_generation += 1;
            add_pike_thread(matcher, program, current_threads, 0, scratch_captures, input, input_index, slice_start, slice_end);
        }

        if current_threads.count == 0 {
            if matched || (anchored && matcher.pike_delayed_threads.count == 0) break;
            if matcher.pike_delayed_threads.count == 0 {
                input_index += 1;
                continue;
            }
        }

        next_threads.count = 0;
        matcher.pike_generation += 1;

        for thread_index: 0..current_threads.count-1 {
            thread := current_threads.data[thread_index];
            instruction := program.instructions.data[thread.instruction_index];
            thread_captures := array_view(matcher.pike_capture_pool, thread.capture_offset, slot_count);

            if instruction.opcode == .MATCH {
                if slot_count > 0 {
                    thread_captures[0].end = input_index;
                    thread_captures[0].matched = true;
                }
                for 0..slot_count-1 best_captures[it] = thread_captures[it];
                matched = true;
                break;
            }

            if input_index >= slice_end continue;

            advance_bytes := match_consuming_instruction(program, instruction, input, input_index, slice_end, false);
            if advance_bytes > 0 {
                if advance_bytes == 1 {
                    add_pike_thread(matcher, program, next_threads, instruction.third_operand, thread_captures, input, input_index + 1, slice_start, slice_end);
                } else {
                    pending: Pike_Delayed_Thread;
                    pending.instruction_index = instruction.third_operand;
                    pending.target_index = input_index + advance_bytes;
                    pending.capture_offset = copy_pike_captures(matcher, thread_captures);
                    array_add(*matcher.pike_delayed_threads, pending);
                }
            }
        }

        delayed_write := 0;
        for delayed_index: 0..matcher.pike_delayed_threads.count-1 {
            delayed := matcher.pike_delayed_threads[delayed_index];
            if delayed.target_index == input_index + 1 {
                delayed_captures := array_view(matcher.pike_capture_pool, delayed.capture_offset, slot_count);
                add_pike_thread(matcher, program, next_threads, delayed.instruction_index, delayed_captures, input, input_index + 1, slice_start, slice_end);
            } else {
                matcher.pike_delayed_threads[delayed_write] = delayed;
                delayed_write += 1;
            }
        }
        matcher.pike_delayed_threads.count = delayed_write;

        if matched && next_threads.count == 0 break;

        temporary := current_threads;
        current_threads = next_threads;
        next_threads = temporary;

        input_index += 1;
    }

    if matched {
        for 0..slot_count-1 captures[it] = best_captures[it];
    }
    return matched;
}

execute_full_backtracker :: (matcher: *RegExp_Matcher, program: *Bytecode_Program, prefilter: *RegExp_Prefilter, input: string, start_index: int, anchored: bool, captures: [] RegExp_Span, reversed: bool = false) -> bool #no_abc {
    if reversed {
        return run_full_backtracker_at(matcher, program, input, start_index, captures, true);
    }

    if anchored {
        return run_full_backtracker_at(matcher, program, input, start_index, captures, false);
    }

    candidate := start_index;
    while candidate <= input.count {
        if prefilter && prefilter.kind != .NONE && candidate < input.count {
            found_position := prefilter_find_candidate(prefilter, input, candidate);
            if found_position == -1 return false;
            candidate = found_position;
        }
        if run_full_backtracker_at(matcher, program, input, candidate, captures, false) {
            return true;
        }
        if matcher.step_limit_exceeded return false;
        candidate += 1;
    }

    return false;
}

Bytecode_Opcode :: enum u8 {
    MATCH;
    JUMP;
    SPLIT_GREEDY;
    SPLIT_LAZY;
    BYTE;
    BYTE_RANGE;
    LITERAL;
    ASCII_BITMAP;
    CODEPOINT_RANGES;
    ANY_UTF8;
    ANY_BYTE;
    ASSERTION;
    SAVE_CAPTURE_START;
    SAVE_CAPTURE_END;
    CLEAR_CAPTURES;
    REPEAT_EMPTY_CHECK_BEGIN;
    REPEAT_EMPTY_CHECK_END;
    BACKREFERENCE;
    BACKREFERENCE_IGNORE_CASE;
    LOOKAHEAD_POSITIVE;
    LOOKAHEAD_NEGATIVE;
    LOOKBEHIND_POSITIVE;
    LOOKBEHIND_NEGATIVE;
}

Bytecode_Instruction :: struct {
    opcode: Bytecode_Opcode;
    first_operand: s32;
    second_operand: s32;
    third_operand: s32;
}

Bytecode_Program :: struct {
    instructions: [] Bytecode_Instruction;
    bitmaps: [] [4] u64;
    codepoint_ranges: [] Codepoint_Range;
    literal_bytes: [] u8;
    subprograms: [] Bytecode_Program;
    capture_count: int;
    reversed: bool;
}

Backtrack_Frame :: struct {
    instruction_index: s32;
    input_index: int;
    undo_index: int;
    empty_check_count: int;
}

Capture_Undo_Entry :: struct {
    slot_index: s32;
    previous_span: RegExp_Span;
}

Empty_Check_Entry :: struct {
    check_id: s32;
    input_index: int;
}

Pike_Thread :: struct {
    instruction_index: s32;
    capture_offset: int;
}

Pike_Delayed_Thread :: struct {
    instruction_index: s32;
    target_index: int;
    capture_offset: int;
}

#scope_file

Bytecode_Compiler :: struct {
    allocator: Allocator;
    instructions: [..] Bytecode_Instruction;
    bitmaps: [..] [4] u64;
    codepoint_ranges: [..] Codepoint_Range;
    literal_bytes: [..] u8;
    subprograms: [..] Bytecode_Program;
    reversed: bool;
    next_empty_check_id: s32;
}

emit_instruction :: (compiler: *Bytecode_Compiler, opcode: Bytecode_Opcode, first_operand: s32, second_operand: s32, third_operand: s32) -> s32 {
    index := cast(s32) compiler.instructions.count;
    instruction: Bytecode_Instruction;
    instruction.opcode = opcode;
    instruction.first_operand = first_operand;
    instruction.second_operand = second_operand;
    instruction.third_operand = third_operand;
    array_add(*compiler.instructions, instruction);
    return index;
}

emit_node :: (compiler: *Bytecode_Compiler, node: *Expression_Node) {
    if !node return;

    if #complete node.kind == {
        case .EMPTY;
            return;

        case .LITERAL;
            literal := node.literal;
            if literal.count == 0 return;
            if literal.count == 1 {
                next_target := cast(s32) (compiler.instructions.count + 1);
                emit_instruction(compiler, .BYTE, cast(s32) literal.data[0], 0, next_target);
                return;
            }
            offset := cast(s32) compiler.literal_bytes.count;
            for 0..literal.count-1 array_add(*compiler.literal_bytes, literal.data[it]);
            next_target := cast(s32) (compiler.instructions.count + 1);
            emit_instruction(compiler, .LITERAL, offset, cast(s32) literal.count, next_target);

        case .CHARACTER_CLASS;
            if node.ranges.count == 0 {
                dead_jump := emit_instruction(compiler, .JUMP, cast(s32) compiler.instructions.count, 0, 0);
                compiler.instructions[dead_jump].first_operand = -1;
                return;
            }
            if node.is_ascii_only && node.ranges.count == 1 {
                low := node.ranges[0].low;
                high := node.ranges[0].high;
                next_target := cast(s32) (compiler.instructions.count + 1);
                if low == high {
                    emit_instruction(compiler, .BYTE, cast(s32) low, 0, next_target);
                } else {
                    emit_instruction(compiler, .BYTE_RANGE, cast(s32) low, cast(s32) high, next_target);
                }
                return;
            }
            if node.is_ascii_only {
                bitmap: [4] u64;
                for node.ranges {
                    codepoint := it.low;
                    while codepoint <= it.high {
                        bitmap[codepoint >> 6] |= (cast(u64) 1) << (codepoint & 63);
                        codepoint += 1;
                    }
                }
                bitmap_index := cast(s32) compiler.bitmaps.count;
                array_add(*compiler.bitmaps, bitmap);
                next_target := cast(s32) (compiler.instructions.count + 1);
                emit_instruction(compiler, .ASCII_BITMAP, bitmap_index, 0, next_target);
                return;
            }
            range_offset := cast(s32) compiler.codepoint_ranges.count;
            for node.ranges array_add(*compiler.codepoint_ranges, it);
            next_target := cast(s32) (compiler.instructions.count + 1);
            emit_instruction(compiler, .CODEPOINT_RANGES, range_offset, cast(s32) node.ranges.count, next_target);

        case .ANY_CHARACTER;
            next_target := cast(s32) (compiler.instructions.count + 1);
            emit_instruction(compiler, .ANY_UTF8, ifx node.dot_all then cast(s32) 1 else cast(s32) 0, 0, next_target);

        case .ASSERTION;
            emit_instruction(compiler, .ASSERTION, cast(s32) node.assertion_kind, 0, cast(s32) (compiler.instructions.count + 1));

        case .CAPTURE;
            if compiler.reversed {
                emit_instruction(compiler, .SAVE_CAPTURE_END, cast(s32) node.capture_index, 0, 0);
                emit_node(compiler, node.child);
                emit_instruction(compiler, .SAVE_CAPTURE_START, cast(s32) node.capture_index, 0, 0);
            } else {
                emit_instruction(compiler, .SAVE_CAPTURE_START, cast(s32) node.capture_index, 0, 0);
                emit_node(compiler, node.child);
                emit_instruction(compiler, .SAVE_CAPTURE_END, cast(s32) node.capture_index, 0, 0);
            }

        case .BACKREFERENCE;
            opcode: Bytecode_Opcode = ifx node.ignore_case then .BACKREFERENCE_IGNORE_CASE else .BACKREFERENCE;
            next_target := cast(s32) (compiler.instructions.count + 1);
            emit_instruction(compiler, opcode, cast(s32) node.backreference_index, 0, next_target);

        case .LOOKAROUND;
            subprogram_reversed := node.lookaround_kind == .POSITIVE_LOOKBEHIND || node.lookaround_kind == .NEGATIVE_LOOKBEHIND;
            subprogram := compile_bytecode_program(node.child, 0, subprogram_reversed, compiler.allocator);
            subprogram_index := cast(s32) compiler.subprograms.count;
            array_add(*compiler.subprograms, subprogram);
            opcode: Bytecode_Opcode = .LOOKAHEAD_POSITIVE;
            if node.lookaround_kind == {
                case .POSITIVE_LOOKAHEAD;  opcode = .LOOKAHEAD_POSITIVE;
                case .NEGATIVE_LOOKAHEAD;  opcode = .LOOKAHEAD_NEGATIVE;
                case .POSITIVE_LOOKBEHIND; opcode = .LOOKBEHIND_POSITIVE;
                case .NEGATIVE_LOOKBEHIND; opcode = .LOOKBEHIND_NEGATIVE;
            }
            next_target := cast(s32) (compiler.instructions.count + 1);
            emit_instruction(compiler, opcode, subprogram_index, 0, next_target);

        case .SEQUENCE;
            if compiler.reversed {
                for < index: 0..node.children.count-1 {
                    emit_node(compiler, node.children[index]);
                }
            } else {
                for node.children emit_node(compiler, it);
            }

        case .ALTERNATION;
            jump_patches: [..] s32;
            jump_patches.allocator = temp;

            for index: 0..node.children.count-1 {
                if index < node.children.count - 1 {
                    split_index := emit_instruction(compiler, .SPLIT_GREEDY, 0, 0, 0);
                    branch_start := cast(s32) compiler.instructions.count;
                    emit_node(compiler, node.children[index]);
                    jump_index := emit_instruction(compiler, .JUMP, 0, 0, 0);
                    array_add(*jump_patches, jump_index);
                    next_branch := cast(s32) compiler.instructions.count;
                    compiler.instructions[split_index].first_operand = branch_start;
                    compiler.instructions[split_index].second_operand = next_branch;
                } else {
                    emit_node(compiler, node.children[index]);
                }
            }

            end_index := cast(s32) compiler.instructions.count;
            for jump_patches compiler.instructions[it].first_operand = end_index;

        case .REPETITION;
            emit_repetition(compiler, node);
    }
}

emit_repetition :: (compiler: *Bytecode_Compiler, node: *Expression_Node) {
    child := node.child;
    minimum_repeat := node.minimum_repeat;
    maximum_repeat := node.maximum_repeat;
    greedy := node.greedy;

    can_match_empty := expression_can_match_empty(child);
    has_captures := expression_contains_capture(child);
    first_capture := 0;
    last_capture := -1;
    if has_captures {
        first_capture = 1000000;
        find_capture_bounds(child, *first_capture, *last_capture);
    }

    if maximum_repeat != -1 && maximum_repeat <= 64 {
        for 0..minimum_repeat-1 {
            if has_captures emit_instruction(compiler, .CLEAR_CAPTURES, cast(s32) first_capture, cast(s32) last_capture, 0);
            emit_node(compiler, child);
        }

        remaining := maximum_repeat - minimum_repeat;
        end_patches: [..] s32;
        end_patches.allocator = temp;

        for 0..remaining-1 {
            split_opcode: Bytecode_Opcode = ifx greedy then .SPLIT_GREEDY else .SPLIT_LAZY;
            split_index := emit_instruction(compiler, split_opcode, 0, 0, 0);
            body_start := cast(s32) compiler.instructions.count;
            if has_captures emit_instruction(compiler, .CLEAR_CAPTURES, cast(s32) first_capture, cast(s32) last_capture, 0);
            check_id: s32 = -1;
            if can_match_empty {
                check_id = compiler.next_empty_check_id;
                compiler.next_empty_check_id += 1;
                emit_instruction(compiler, .REPEAT_EMPTY_CHECK_BEGIN, check_id, 0, 0);
            }
            emit_node(compiler, child);
            if check_id != -1 {
                emit_instruction(compiler, .REPEAT_EMPTY_CHECK_END, check_id, 0, 0);
            }
            array_add(*end_patches, split_index);
            if greedy {
                compiler.instructions[split_index].first_operand = body_start;
            } else {
                compiler.instructions[split_index].second_operand = body_start;
            }
        }

        after_index := cast(s32) compiler.instructions.count;
        for end_patches {
            if greedy {
                compiler.instructions[it].second_operand = after_index;
            } else {
                compiler.instructions[it].first_operand = after_index;
            }
        }
        return;
    }

    for 0..minimum_repeat-1 {
        if has_captures emit_instruction(compiler, .CLEAR_CAPTURES, cast(s32) first_capture, cast(s32) last_capture, 0);
        emit_node(compiler, child);
    }

    split_opcode: Bytecode_Opcode = ifx greedy then .SPLIT_GREEDY else .SPLIT_LAZY;
    loop_split := emit_instruction(compiler, split_opcode, 0, 0, 0);
    body_start := cast(s32) compiler.instructions.count;
    if has_captures emit_instruction(compiler, .CLEAR_CAPTURES, cast(s32) first_capture, cast(s32) last_capture, 0);
    check_id: s32 = -1;
    if can_match_empty {
        check_id = compiler.next_empty_check_id;
        compiler.next_empty_check_id += 1;
        emit_instruction(compiler, .REPEAT_EMPTY_CHECK_BEGIN, check_id, 0, 0);
    }
    emit_node(compiler, child);
    if check_id != -1 {
        emit_instruction(compiler, .REPEAT_EMPTY_CHECK_END, check_id, 0, 0);
    }
    emit_instruction(compiler, .JUMP, loop_split, 0, 0);
    after_index := cast(s32) compiler.instructions.count;

    if greedy {
        compiler.instructions[loop_split].first_operand = body_start;
        compiler.instructions[loop_split].second_operand = after_index;
    } else {
        compiler.instructions[loop_split].first_operand = after_index;
        compiler.instructions[loop_split].second_operand = body_start;
    }
}

find_capture_bounds :: (node: *Expression_Node, minimum_capture: *int, maximum_capture: *int) {
    if !node return;
    if node.kind == .CAPTURE {
        if node.capture_index < minimum_capture.* minimum_capture.* = node.capture_index;
        if node.capture_index > maximum_capture.* maximum_capture.* = node.capture_index;
    }
    if node.child find_capture_bounds(node.child, minimum_capture, maximum_capture);
    for node.children find_capture_bounds(it, minimum_capture, maximum_capture);
}

run_bounded_backtracker_from :: (matcher: *RegExp_Matcher, program: *Bytecode_Program, input: string, slice_start: int, slice_end: int, start_index: int, position_count: int, captures: [] RegExp_Span) -> bool #no_abc {
    reset_captures(captures);
    if captures.count > 0 {
        captures[0].start = start_index;
        captures[0].matched = true;
    }

    matcher.backtrack_frames.count = 0;
    matcher.capture_undo_log.count = 0;

    push_frame(matcher, 0, start_index, 0, 0);

    while matcher.backtrack_frames.count > 0 {
        frame := pop_frame(matcher);
        undo_captures(matcher, captures, frame.undo_index);

        instruction_index := frame.instruction_index;
        input_index := frame.input_index;

        while true {
            if instruction_index < 0 break;
            bit_index := cast(int) instruction_index * position_count + (input_index - slice_start);
            word_index := bit_index >> 6;
            bit_mask := (cast(u64) 1) << (bit_index & 63);
            if (matcher.visited_bits.data[word_index] & bit_mask) != 0 break;
            matcher.visited_bits.data[word_index] |= bit_mask;

            instruction := program.instructions.data[instruction_index];
            if #complete instruction.opcode == {
                case .MATCH;
                    if captures.count > 0 {
                        captures[0].end = input_index;
                        captures[0].matched = true;
                    }
                    return true;

                case .JUMP;
                    instruction_index = instruction.first_operand;

                case .SPLIT_GREEDY; #through;
                case .SPLIT_LAZY;
                    push_frame(matcher, instruction.second_operand, input_index, matcher.capture_undo_log.count, 0);
                    instruction_index = instruction.first_operand;

                case .SAVE_CAPTURE_START;
                    slot_index := instruction.first_operand;
                    if slot_index >= 0 && slot_index < captures.count {
                        record_capture_undo(matcher, captures, slot_index);
                        captures[slot_index].start = input_index;
                    }
                    instruction_index += 1;

                case .SAVE_CAPTURE_END;
                    slot_index := instruction.first_operand;
                    if slot_index >= 0 && slot_index < captures.count {
                        record_capture_undo(matcher, captures, slot_index);
                        captures[slot_index].end = input_index;
                        captures[slot_index].matched = true;
                    }
                    instruction_index += 1;

                case .CLEAR_CAPTURES;
                    for slot_index: instruction.first_operand..instruction.second_operand {
                        if slot_index >= 0 && slot_index < captures.count && captures[slot_index].matched {
                            record_capture_undo(matcher, captures, slot_index);
                            captures[slot_index] = .{};
                        }
                    }
                    instruction_index += 1;

                case .ASSERTION;
                    if check_assertion(cast(Assertion_Kind) instruction.first_operand, input, input_index, slice_start, slice_end) {
                        instruction_index = instruction.third_operand;
                    } else {
                        break;
                    }

                case .BYTE; #through;
                case .BYTE_RANGE; #through;
                case .LITERAL; #through;
                case .ASCII_BITMAP; #through;
                case .CODEPOINT_RANGES; #through;
                case .ANY_UTF8; #through;
                case .ANY_BYTE;
                    advance_bytes := match_consuming_instruction(program, instruction, input, input_index, slice_end, false);
                    if advance_bytes == 0 break;
                    input_index += advance_bytes;
                    instruction_index = instruction.third_operand;

                case .REPEAT_EMPTY_CHECK_BEGIN; #through;
                case .REPEAT_EMPTY_CHECK_END;
                    instruction_index += 1;

                case .BACKREFERENCE; #through;
                case .BACKREFERENCE_IGNORE_CASE; #through;
                case .LOOKAHEAD_POSITIVE; #through;
                case .LOOKAHEAD_NEGATIVE; #through;
                case .LOOKBEHIND_POSITIVE; #through;
                case .LOOKBEHIND_NEGATIVE;
                    break;
            }
        }
    }

    reset_captures(captures);
    return false;
}

run_full_backtracker_at :: (matcher: *RegExp_Matcher, program: *Bytecode_Program, input: string, start_index: int, captures: [] RegExp_Span, reversed: bool) -> bool #no_abc {
    reset_captures(captures);
    if captures.count > 0 {
        captures[0].start = start_index;
        captures[0].matched = true;
    }

    frame_base := matcher.backtrack_frames.count;
    undo_base := matcher.capture_undo_log.count;
    empty_base := matcher.empty_check_stack.count;

    push_frame(matcher, 0, start_index, undo_base, empty_base);
    limit := ifx reversed then 0 else input.count;

    while matcher.backtrack_frames.count > frame_base {
        if matcher.step_limit > 0 {
            matcher.steps_taken += 1;
            if matcher.steps_taken > matcher.step_limit {
                matcher.step_limit_exceeded = true;
                break;
            }
        }

        frame := pop_frame(matcher);
        undo_captures(matcher, captures, frame.undo_index);
        matcher.empty_check_stack.count = frame.empty_check_count;

        instruction_index := frame.instruction_index;
        input_index := frame.input_index;

        while true {
            if instruction_index < 0 break;
            instruction := program.instructions.data[instruction_index];

            if #complete instruction.opcode == {
                case .MATCH;
                    if captures.count > 0 {
                        captures[0].end = input_index;
                        captures[0].matched = true;
                    }
                    matcher.backtrack_frames.count = frame_base;
                    matcher.capture_undo_log.count = undo_base;
                    matcher.empty_check_stack.count = empty_base;
                    return true;

                case .JUMP;
                    instruction_index = instruction.first_operand;

                case .SPLIT_GREEDY; #through;
                case .SPLIT_LAZY;
                    push_frame(matcher, instruction.second_operand, input_index, matcher.capture_undo_log.count, matcher.empty_check_stack.count);
                    instruction_index = instruction.first_operand;

                case .SAVE_CAPTURE_START;
                    slot_index := instruction.first_operand;
                    if slot_index >= 0 && slot_index < captures.count {
                        record_capture_undo(matcher, captures, slot_index);
                        captures[slot_index].start = input_index;
                    }
                    instruction_index += 1;

                case .SAVE_CAPTURE_END;
                    slot_index := instruction.first_operand;
                    if slot_index >= 0 && slot_index < captures.count {
                        record_capture_undo(matcher, captures, slot_index);
                        captures[slot_index].end = input_index;
                        captures[slot_index].matched = true;
                    }
                    instruction_index += 1;

                case .CLEAR_CAPTURES;
                    for slot_index: instruction.first_operand..instruction.second_operand {
                        if slot_index >= 0 && slot_index < captures.count && captures[slot_index].matched {
                            record_capture_undo(matcher, captures, slot_index);
                            captures[slot_index] = .{};
                        }
                    }
                    instruction_index += 1;

                case .REPEAT_EMPTY_CHECK_BEGIN;
                    array_add(*matcher.empty_check_stack, .{ check_id = instruction.first_operand, input_index = input_index });
                    instruction_index += 1;

                case .REPEAT_EMPTY_CHECK_END;
                    matched_empty := false;
                    if matcher.empty_check_stack.count > empty_base {
                        entry := matcher.empty_check_stack[matcher.empty_check_stack.count - 1];
                        matcher.empty_check_stack.count -= 1;
                        if entry.check_id == instruction.first_operand && entry.input_index == input_index {
                            matched_empty = true;
                        }
                    }
                    if matched_empty break;
                    instruction_index += 1;

                case .ASSERTION;
                    if check_assertion(cast(Assertion_Kind) instruction.first_operand, input, input_index, 0, input.count) {
                        instruction_index = instruction.third_operand;
                    } else {
                        break;
                    }

                case .BYTE; #through;
                case .BYTE_RANGE; #through;
                case .LITERAL; #through;
                case .ASCII_BITMAP; #through;
                case .CODEPOINT_RANGES; #through;
                case .ANY_UTF8; #through;
                case .ANY_BYTE;
                    advance_bytes := match_consuming_instruction(program, instruction, input, input_index, limit, reversed);
                    if advance_bytes == 0 break;
                    if reversed {
                        input_index -= advance_bytes;
                    } else {
                        input_index += advance_bytes;
                    }
                    instruction_index = instruction.third_operand;

                case .BACKREFERENCE; #through;
                case .BACKREFERENCE_IGNORE_CASE;
                    slot_index := instruction.first_operand;
                    if slot_index < 0 || slot_index >= captures.count || !captures[slot_index].matched {
                        instruction_index = instruction.third_operand;
                        continue;
                    }
                    captured := captures[slot_index];
                    captured_slice := slice(input, captured.start, captured.end - captured.start);
                    if captured_slice.count == 0 {
                        instruction_index = instruction.third_operand;
                        continue;
                    }
                    ignore_case := instruction.opcode == .BACKREFERENCE_IGNORE_CASE;
                    if reversed {
                        if input_index < captured_slice.count break;
                        compare_start := input_index - captured_slice.count;
                        if slices_match(input, compare_start, captured_slice, ignore_case) {
                            input_index = compare_start;
                            instruction_index = instruction.third_operand;
                        } else {
                            break;
                        }
                    } else {
                        if input_index + captured_slice.count > input.count break;
                        if slices_match(input, input_index, captured_slice, ignore_case) {
                            input_index += captured_slice.count;
                            instruction_index = instruction.third_operand;
                        } else {
                            break;
                        }
                    }

                case .LOOKAHEAD_POSITIVE; #through;
                case .LOOKAHEAD_NEGATIVE; #through;
                case .LOOKBEHIND_POSITIVE; #through;
                case .LOOKBEHIND_NEGATIVE;
                    subprogram := *program.subprograms[instruction.first_operand];
                    sub_reversed := instruction.opcode == .LOOKBEHIND_POSITIVE || instruction.opcode == .LOOKBEHIND_NEGATIVE;
                    sub_matched := run_full_backtracker_at(matcher, subprogram, input, input_index, .[], sub_reversed);
                    if matcher.step_limit_exceeded {
                        matcher.backtrack_frames.count = frame_base;
                        matcher.capture_undo_log.count = undo_base;
                        matcher.empty_check_stack.count = empty_base;
                        reset_captures(captures);
                        return false;
                    }
                    want_match := instruction.opcode == .LOOKAHEAD_POSITIVE || instruction.opcode == .LOOKBEHIND_POSITIVE;
                    if sub_matched == want_match {
                        instruction_index = instruction.third_operand;
                    } else {
                        break;
                    }
            }
        }
    }

    matcher.backtrack_frames.count = frame_base;
    matcher.capture_undo_log.count = undo_base;
    matcher.empty_check_stack.count = empty_base;
    reset_captures(captures);
    return false;
}

slices_match :: (input: string, start_index: int, needle: string, ignore_case: bool) -> bool #no_abc {
    if !ignore_case {
        return memcmp(input.data + start_index, needle.data, needle.count) == 0;
    }

    input_cursor := start_index;
    needle_cursor := 0;
    while needle_cursor < needle.count {
        input_codepoint, input_length := decode_utf8_forward(input, input_cursor);
        needle_codepoint, needle_length := decode_utf8_forward(needle, needle_cursor);
        if fold_codepoint(input_codepoint, true) != fold_codepoint(needle_codepoint, true) {
            return false;
        }
        input_cursor += input_length;
        needle_cursor += needle_length;
    }
    return true;
}

match_consuming_instruction :: (program: *Bytecode_Program, instruction: Bytecode_Instruction, input: string, input_index: int, limit: int, reversed: bool) -> int #no_abc {
    if reversed {
        if input_index <= limit return 0;
    } else {
        if input_index >= limit return 0;
    }

    if instruction.opcode == {
        case .BYTE;
            byte_index := ifx reversed then input_index - 1 else input_index;
            return ifx input.data[byte_index] == cast(u8) instruction.first_operand then 1 else 0;

        case .BYTE_RANGE;
            byte_index := ifx reversed then input_index - 1 else input_index;
            byte_value := input.data[byte_index];
            return ifx byte_value >= cast(u8) instruction.first_operand && byte_value <= cast(u8) instruction.second_operand then 1 else 0;

        case .ANY_BYTE;
            return 1;

        case .LITERAL;
            length := cast(int) instruction.second_operand;
            if reversed {
                if input_index - length < limit return 0;
                if memcmp(input.data + input_index - length, program.literal_bytes.data + instruction.first_operand, length) == 0 {
                    return length;
                }
                return 0;
            }
            if input_index + length > limit return 0;
            if memcmp(input.data + input_index, program.literal_bytes.data + instruction.first_operand, length) == 0 {
                return length;
            }
            return 0;

        case .ASCII_BITMAP;
            byte_index := ifx reversed then input_index - 1 else input_index;
            byte_value := input.data[byte_index];
            bitmap := program.bitmaps.data[instruction.first_operand];
            return ifx (bitmap[byte_value >> 6] & ((cast(u64) 1) << (byte_value & 63))) != 0 then 1 else 0;

        case .CODEPOINT_RANGES;
            codepoint: u32 = ---;
            byte_length: int = ---;
            if reversed {
                codepoint, byte_length = decode_utf8_backward(input, input_index);
            } else {
                codepoint, byte_length = decode_utf8_forward(input, input_index);
            }
            ranges := array_view(program.codepoint_ranges, instruction.first_operand, instruction.second_operand);
            return ifx codepoint_in_ranges(ranges, codepoint) then byte_length else 0;

        case .ANY_UTF8;
            codepoint: u32 = ---;
            byte_length: int = ---;
            if reversed {
                codepoint, byte_length = decode_utf8_backward(input, input_index);
            } else {
                codepoint, byte_length = decode_utf8_forward(input, input_index);
            }
            if instruction.first_operand == 0 && is_ecmascript_line_terminator(codepoint) return 0;
            return byte_length;
    }

    return 0;
}

check_assertion :: (kind: Assertion_Kind, input: string, input_index: int, slice_start: int, slice_end: int) -> bool #no_abc {
    if #complete kind == {
        case .START_OF_INPUT;
            return input_index == 0;

        case .END_OF_INPUT;
            return input_index == input.count;

        case .START_OF_LINE;
            if input_index == 0 return true;
            codepoint, _ := decode_utf8_backward(input, input_index);
            return is_ecmascript_line_terminator(codepoint);

        case .END_OF_LINE;
            if input_index == input.count return true;
            codepoint, _ := decode_utf8_forward(input, input_index);
            return is_ecmascript_line_terminator(codepoint);

        case .WORD_BOUNDARY;
            left_word := input_index > 0 && is_ascii_word_byte(input.data[input_index - 1]);
            right_word := input_index < input.count && is_ascii_word_byte(input.data[input_index]);
            return left_word != right_word;

        case .NON_WORD_BOUNDARY;
            left_word := input_index > 0 && is_ascii_word_byte(input.data[input_index - 1]);
            right_word := input_index < input.count && is_ascii_word_byte(input.data[input_index]);
            return left_word == right_word;
    }
}

push_frame :: inline (matcher: *RegExp_Matcher, instruction_index: s32, input_index: int, undo_index: int, empty_check_count: int) {
    frame: Backtrack_Frame;
    frame.instruction_index = instruction_index;
    frame.input_index = input_index;
    frame.undo_index = undo_index;
    frame.empty_check_count = empty_check_count;
    array_add(*matcher.backtrack_frames, frame);
}

pop_frame :: inline (matcher: *RegExp_Matcher) -> Backtrack_Frame #no_abc {
    last_index := matcher.backtrack_frames.count - 1;
    frame := matcher.backtrack_frames.data[last_index];
    matcher.backtrack_frames.count = last_index;
    return frame;
}

record_capture_undo :: inline (matcher: *RegExp_Matcher, captures: [] RegExp_Span, slot_index: s32) #no_abc {
    entry: Capture_Undo_Entry;
    entry.slot_index = slot_index;
    entry.previous_span = captures.data[slot_index];
    array_add(*matcher.capture_undo_log, entry);
}

undo_captures :: inline (matcher: *RegExp_Matcher, captures: [] RegExp_Span, target_undo_index: int) #no_abc {
    while matcher.capture_undo_log.count > target_undo_index {
        last_index := matcher.capture_undo_log.count - 1;
        entry := matcher.capture_undo_log.data[last_index];
        matcher.capture_undo_log.count = last_index;
        captures.data[entry.slot_index] = entry.previous_span;
    }
}

reset_captures :: inline (captures: [] RegExp_Span) #no_abc {
    for 0..captures.count-1 captures.data[it] = .{};
}

ensure_word_capacity :: (buffer: *[..] u64, required_words: int) {
    if buffer.count < required_words {
        array_resize(buffer, required_words, initialize = false);
    }
}

ensure_pike_capacity :: (matcher: *RegExp_Matcher, instruction_count: int, slot_count: int) {
    if matcher.pike_seen_generation.count < instruction_count {
        array_resize(*matcher.pike_seen_generation, instruction_count, initialize = true);
    }
    matcher.pike_capture_pool.count = 0;
    matcher.pike_delayed_threads.count = 0;
}

allocate_pike_captures :: (matcher: *RegExp_Matcher, slot_count: int) -> [] RegExp_Span {
    if slot_count == 0 return .[];
    offset := matcher.pike_capture_pool.count;
    array_resize(*matcher.pike_capture_pool, offset + slot_count, initialize = false);
    return array_view(matcher.pike_capture_pool, offset, slot_count);
}

copy_pike_captures :: (matcher: *RegExp_Matcher, source: [] RegExp_Span) -> int {
    if source.count == 0 return 0;
    offset := matcher.pike_capture_pool.count;
    array_resize(*matcher.pike_capture_pool, offset + source.count, initialize = false);
    memcpy(matcher.pike_capture_pool.data + offset, source.data, source.count * size_of(RegExp_Span));
    return offset;
}

add_pike_thread :: (matcher: *RegExp_Matcher, program: *Bytecode_Program, thread_list: *[..] Pike_Thread, instruction_index: s32, captures: [] RegExp_Span, input: string, input_index: int, slice_start: int, slice_end: int) #no_abc {
    if instruction_index < 0 return;
    if matcher.pike_seen_generation.data[instruction_index] == matcher.pike_generation return;
    matcher.pike_seen_generation.data[instruction_index] = matcher.pike_generation;

    instruction := program.instructions.data[instruction_index];
    if instruction.opcode == {
        case .JUMP;
            add_pike_thread(matcher, program, thread_list, instruction.first_operand, captures, input, input_index, slice_start, slice_end);

        case .SPLIT_GREEDY; #through;
        case .SPLIT_LAZY;
            add_pike_thread(matcher, program, thread_list, instruction.first_operand, captures, input, input_index, slice_start, slice_end);
            add_pike_thread(matcher, program, thread_list, instruction.second_operand, captures, input, input_index, slice_start, slice_end);

        case .SAVE_CAPTURE_START;
            saved_span := RegExp_Span.{};
            slot_index := instruction.first_operand;
            if slot_index >= 0 && slot_index < captures.count {
                saved_span = captures.data[slot_index];
                captures.data[slot_index].start = input_index;
            }
            add_pike_thread(matcher, program, thread_list, instruction_index + 1, captures, input, input_index, slice_start, slice_end);
            if slot_index >= 0 && slot_index < captures.count {
                captures.data[slot_index] = saved_span;
            }

        case .SAVE_CAPTURE_END;
            saved_span := RegExp_Span.{};
            slot_index := instruction.first_operand;
            if slot_index >= 0 && slot_index < captures.count {
                saved_span = captures.data[slot_index];
                captures.data[slot_index].end = input_index;
                captures.data[slot_index].matched = true;
            }
            add_pike_thread(matcher, program, thread_list, instruction_index + 1, captures, input, input_index, slice_start, slice_end);
            if slot_index >= 0 && slot_index < captures.count {
                captures.data[slot_index] = saved_span;
            }

        case .CLEAR_CAPTURES;
            saved_spans: [..] RegExp_Span;
            saved_spans.allocator = temp;
            start_slot := instruction.first_operand;
            end_slot := instruction.second_operand;
            for slot_index: start_slot..end_slot {
                if slot_index >= 0 && slot_index < captures.count {
                    array_add(*saved_spans, captures.data[slot_index]);
                    captures.data[slot_index] = .{};
                } else {
                    array_add(*saved_spans, .{});
                }
            }
            add_pike_thread(matcher, program, thread_list, instruction_index + 1, captures, input, input_index, slice_start, slice_end);
            saved_index := 0;
            for slot_index: start_slot..end_slot {
                if slot_index >= 0 && slot_index < captures.count {
                    captures.data[slot_index] = saved_spans[saved_index];
                }
                saved_index += 1;
            }

        case .ASSERTION;
            if check_assertion(cast(Assertion_Kind) instruction.first_operand, input, input_index, slice_start, slice_end) {
                add_pike_thread(matcher, program, thread_list, instruction.third_operand, captures, input, input_index, slice_start, slice_end);
            }

        case .REPEAT_EMPTY_CHECK_BEGIN; #through;
        case .REPEAT_EMPTY_CHECK_END;
            add_pike_thread(matcher, program, thread_list, instruction_index + 1, captures, input, input_index, slice_start, slice_end);

        case;
            capture_offset := copy_pike_captures(matcher, captures);
            array_add(thread_list, .{ instruction_index = instruction_index, capture_offset = capture_offset });
    }
}
