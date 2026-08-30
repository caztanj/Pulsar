optimize_bytecode :: (program: *Bytecode_Program) {
    for program.functions optimize_function_bytecode(it);
}

#scope_file

optimize_function_bytecode :: (function: *Bytecode_Function) {
    if function.instructions.count == 0 return;

    remove_dead_instructions(function);
    jump_threading(function);
}

remove_dead_instructions :: (function: *Bytecode_Function) {
    if function.instructions.count == 0 return;

    old_count := function.instructions.count;
    old_to_new: [] int;
    {
        push_allocator(temp);
        old_to_new = NewArray(old_count + 1, int);
    }

    new_instructions: [..] Instruction;
    new_instructions.allocator = function.instructions.allocator;
    array_reserve(*new_instructions, old_count);

    for instruction_index: 0..old_count - 1 {
        instruction := *function.instructions[instruction_index];

        should_remove :=  instruction.op_code == .MOVE        && instruction.dest == instruction.arg1;
        should_remove ||= instruction.op_code == .LOAD_LOCAL  && instruction.dest == cast(u16) instruction.imm;
        should_remove ||= instruction.op_code == .STORE_LOCAL && instruction.arg1 == cast(u16) instruction.imm;
        should_remove ||= instruction.op_code == .JUMP        && instruction.imm == instruction_index + 1;

        if should_remove {
            old_to_new[instruction_index] = new_instructions.count;
        } else {
            old_to_new[instruction_index] = new_instructions.count;
            array_add(*new_instructions, instruction.*);
        }
    }
    old_to_new[old_count] = new_instructions.count;

    for * new_instructions {
        is_jump :=  it.op_code == .JUMP;
        is_jump ||= it.op_code == .JUMP_IF_FALSE;
        is_jump ||= it.op_code == .JUMP_IF_TRUE;
        is_jump ||= it.op_code == .JUMP_IF_NOT_NULLISH;
        is_jump ||= it.op_code == .JUMP_IF_LESS_THAN;
        is_jump ||= it.op_code == .JUMP_IF_LOCAL_LESS_THAN_CONST;
        is_jump ||= it.op_code == .ITERATOR_NEXT;
        is_jump ||= it.op_code == .TRY_CONTEXT;

        if is_jump {
            old_target := it.imm;
            if old_target >= 0 && old_target <= old_count {
                it.imm = cast(s32) old_to_new[old_target];
            }
        }
    }

    array_free(function.instructions);
    function.instructions = new_instructions;
}

jump_threading :: (function: *Bytecode_Function) {
    for * function.instructions {
        is_jump :=  it.op_code == .JUMP;
        is_jump ||= it.op_code == .JUMP_IF_FALSE;
        is_jump ||= it.op_code == .JUMP_IF_TRUE;
        is_jump ||= it.op_code == .JUMP_IF_NOT_NULLISH;
        is_jump ||= it.op_code == .JUMP_IF_LESS_THAN;
        is_jump ||= it.op_code == .JUMP_IF_LOCAL_LESS_THAN_CONST;
        is_jump ||= it.op_code == .ITERATOR_NEXT;
        is_jump ||= it.op_code == .TRY_CONTEXT;

        if is_jump {
            target := it.imm;

            for 0..9 {
                if target >= function.instructions.count break;

                target_instruction := function.instructions[target];

                if target_instruction.op_code == .JUMP target = target_instruction.imm;
                else break;
            }

            it.imm = target;
        }
    }
}
