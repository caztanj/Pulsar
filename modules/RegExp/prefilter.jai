#scope_module

build_teddy_tables :: (prefilter: *RegExp_Prefilter, allocator: Allocator) {
    if prefilter.literals.count == 0 return;

    bucket_count := min(prefilter.literals.count, 8);
    prefilter.teddy_bucket_count = bucket_count;

    bucket_lists: [8] [..] int;
    for bucket_index: 0..7 {
        bucket_lists[bucket_index].allocator = temp;
    }

    minimum_length := prefilter.literals[0].count;
    for prefilter.literals {
        if it.count < minimum_length minimum_length = it.count;
        bucket_index := it_index & 7;
        array_add(*bucket_lists[bucket_index], it_index);
        first_byte := it[0];
        low_nibble := first_byte & 0x0F;
        high_nibble := first_byte >> 4;
        bit := cast(u8) (1 << bucket_index);
        prefilter.teddy_low_masks[low_nibble] |= bit;
        prefilter.teddy_high_masks[high_nibble] |= bit;
    }

    prefilter.teddy_minimum_length = minimum_length;

    for bucket_index: 0..bucket_count-1 {
        list := bucket_lists[bucket_index];
        prefilter.teddy_buckets[bucket_index] = NewArray(list.count, int,, allocator);
        for list prefilter.teddy_buckets[bucket_index][it_index] = it;
    }

    prefilter.teddy_enabled = true;
}

prefilter_find_candidate :: (prefilter: *RegExp_Prefilter, input: string, start_index: int) -> int #no_abc {
    if start_index >= input.count return -1;

    if #complete prefilter.kind == {
        case .NONE;
            return start_index;

        case .EXACT_LITERAL; #through;
        case .PREFIX_LITERAL;
            return find_literal_simd(input, prefilter.literal, start_index);

        case .EXACT_LITERAL_SET;
            found, match_start, _ := find_teddy_simd(input, prefilter, start_index);
            if !found return -1;
            return match_start;

        case .INNER_LITERAL;
            search_start := start_index + prefilter.inner_minimum_offset;
            if search_start >= input.count return -1;
            position := find_literal_simd(input, prefilter.literal, search_start);
            if position == -1 return -1;
            return start_index;

        case .FIRST_BYTE;
            return find_byte_simd(input, prefilter.first_bytes[0], start_index);

        case .FIRST_TWO_BYTES;
            return find_two_bytes_simd(input, prefilter.first_bytes[0], prefilter.first_bytes[1], start_index);

        case .FIRST_THREE_BYTES;
            return find_three_bytes_simd(input, prefilter.first_bytes[0], prefilter.first_bytes[1], prefilter.first_bytes[2], start_index);

        case .FIRST_BYTE_BITMAP;
            return find_bitmap_byte(input, *prefilter.first_byte_bitmap, start_index);
    }
}

prefilter_match_exact :: (prefilter: *RegExp_Prefilter, input: string, start_index: int, anchored: bool) -> found: bool, match_start: int, match_end: int #no_abc {
    if prefilter.kind == .EXACT_LITERAL {
        needle := prefilter.literal;
        if needle.count == 0 return true, start_index, start_index;
        if start_index + needle.count > input.count return false, 0, 0;
        if anchored {
            if memcmp(input.data + start_index, needle.data, needle.count) == 0 {
                return true, start_index, start_index + needle.count;
            }
            return false, 0, 0;
        }
        position := find_literal_simd(input, needle, start_index);
        if position == -1 return false, 0, 0;
        return true, position, position + needle.count;
    }

    if prefilter.kind == .EXACT_LITERAL_SET {
        if anchored {
            found, match_start, match_end := match_literal_set_at(prefilter.literals, input, start_index);
            return found, match_start, match_end;
        }
        found, match_start, match_end := find_teddy_simd(input, prefilter, start_index);
        return found, match_start, match_end;
    }

    return false, 0, 0;
}

find_byte_simd :: (input: string, target_byte: u8, start_index: int) -> int #no_abc {
    cursor := start_index;
    count := input.count;

    #if CPU == .X64 {
        if count - cursor >= 16 {
            broadcast_value: u32 = cast(u32) target_byte;
            #asm {
                movd        pattern_register:, broadcast_value;
                punpcklbw.x pattern_register, pattern_register;
                punpcklwd.x pattern_register, pattern_register;
                pshufd.x    pattern_register, pattern_register, 0;
            }

            while count - cursor >= 16 {
                pointer := input.data + cursor;
                mask: u32 = ---;
                bit_offset: u32 = ---;
                #asm {
                    movdqu.x   chunk:, [pointer];
                    pcmpeqb.x  chunk, pattern_register;
                    pmovmskb.x mask, chunk;
                    bsf.d      bit_offset, mask;
                }
                if mask != 0 return cursor + cast(int) bit_offset;
                cursor += 16;
            }
        }
    }

    while cursor < count {
        if input.data[cursor] == target_byte return cursor;
        cursor += 1;
    }

    return -1;
}

find_two_bytes_simd :: (input: string, first_byte: u8, second_byte: u8, start_index: int) -> int #no_abc {
    cursor := start_index;
    count := input.count;

    #if CPU == .X64 {
        if count - cursor >= 16 {
            first_value: u32 = cast(u32) first_byte;
            second_value: u32 = cast(u32) second_byte;
            #asm {
                movd        first_vector:, first_value;
                punpcklbw.x first_vector, first_vector;
                punpcklwd.x first_vector, first_vector;
                pshufd.x    first_vector, first_vector, 0;

                movd        second_vector:, second_value;
                punpcklbw.x second_vector, second_vector;
                punpcklwd.x second_vector, second_vector;
                pshufd.x    second_vector, second_vector, 0;
            }

            while count - cursor >= 16 {
                pointer := input.data + cursor;
                mask: u32 = ---;
                bit_offset: u32 = ---;
                #asm {
                    movdqu.x   chunk:, [pointer];
                    movdqu.x   second_chunk:, chunk;
                    pcmpeqb.x  chunk, first_vector;
                    pcmpeqb.x  second_chunk, second_vector;
                    por.x      chunk, second_chunk;
                    pmovmskb.x mask, chunk;
                    bsf.d      bit_offset, mask;
                }
                if mask != 0 return cursor + cast(int) bit_offset;
                cursor += 16;
            }
        }
    }

    while cursor < count {
        current := input.data[cursor];
        if current == first_byte || current == second_byte return cursor;
        cursor += 1;
    }

    return -1;
}

find_three_bytes_simd :: (input: string, first_byte: u8, second_byte: u8, third_byte: u8, start_index: int) -> int #no_abc {
    cursor := start_index;
    count := input.count;

    #if CPU == .X64 {
        if count - cursor >= 16 {
            first_value: u32 = cast(u32) first_byte;
            second_value: u32 = cast(u32) second_byte;
            third_value: u32 = cast(u32) third_byte;
            #asm {
                movd        first_vector:, first_value;
                punpcklbw.x first_vector, first_vector;
                punpcklwd.x first_vector, first_vector;
                pshufd.x    first_vector, first_vector, 0;

                movd        second_vector:, second_value;
                punpcklbw.x second_vector, second_vector;
                punpcklwd.x second_vector, second_vector;
                pshufd.x    second_vector, second_vector, 0;

                movd        third_vector:, third_value;
                punpcklbw.x third_vector, third_vector;
                punpcklwd.x third_vector, third_vector;
                pshufd.x    third_vector, third_vector, 0;
            }

            while count - cursor >= 16 {
                pointer := input.data + cursor;
                mask: u32 = ---;
                bit_offset: u32 = ---;
                #asm {
                    movdqu.x   chunk:, [pointer];
                    movdqu.x   second_chunk:, chunk;
                    movdqu.x   third_chunk:, chunk;
                    pcmpeqb.x  chunk, first_vector;
                    pcmpeqb.x  second_chunk, second_vector;
                    pcmpeqb.x  third_chunk, third_vector;
                    por.x      chunk, second_chunk;
                    por.x      chunk, third_chunk;
                    pmovmskb.x mask, chunk;
                    bsf.d      bit_offset, mask;
                }
                if mask != 0 return cursor + cast(int) bit_offset;
                cursor += 16;
            }
        }
    }

    while cursor < count {
        current := input.data[cursor];
        if current == first_byte || current == second_byte || current == third_byte return cursor;
        cursor += 1;
    }

    return -1;
}

find_literal_simd :: (input: string, needle: string, start_index: int) -> int #no_abc {
    needle_length := needle.count;
    if needle_length == 0 return start_index;
    if start_index + needle_length > input.count return -1;
    if needle_length == 1 return find_byte_simd(input, needle.data[0], start_index);

    first_byte := needle.data[0];
    last_byte := needle.data[needle_length - 1];
    last_offset := needle_length - 1;
    maximum_start := input.count - needle_length;
    cursor := start_index;

    #if CPU == .X64 {
        if maximum_start - cursor >= 16 {
            first_value: u32 = cast(u32) first_byte;
            last_value: u32 = cast(u32) last_byte;
            #asm {
                movd        first_vector:, first_value;
                punpcklbw.x first_vector, first_vector;
                punpcklwd.x first_vector, first_vector;
                pshufd.x    first_vector, first_vector, 0;

                movd        last_vector:, last_value;
                punpcklbw.x last_vector, last_vector;
                punpcklwd.x last_vector, last_vector;
                pshufd.x    last_vector, last_vector, 0;
            }

            while maximum_start - cursor >= 16 {
                first_pointer := input.data + cursor;
                last_pointer := first_pointer + last_offset;
                mask: u32 = ---;
                #asm {
                    movdqu.x   first_chunk:, [first_pointer];
                    movdqu.x   last_chunk:, [last_pointer];
                    pcmpeqb.x  first_chunk, first_vector;
                    pcmpeqb.x  last_chunk, last_vector;
                    pand.x     first_chunk, last_chunk;
                    pmovmskb.x mask, first_chunk;
                }

                while mask != 0 {
                    bit_offset: u32 = ---;
                    #asm {
                        bsf.d bit_offset, mask;
                    }
                    candidate := cursor + cast(int) bit_offset;
                    if needle_length == 2 || memcmp(input.data + candidate + 1, needle.data + 1, needle_length - 2) == 0 {
                        return candidate;
                    }
                    mask &= mask - 1;
                }

                cursor += 16;
            }
        }
    }

    while cursor <= maximum_start {
        if input.data[cursor] == first_byte && input.data[cursor + last_offset] == last_byte {
            if needle_length == 2 || memcmp(input.data + cursor + 1, needle.data + 1, needle_length - 2) == 0 {
                return cursor;
            }
        }
        cursor += 1;
    }

    return -1;
}

find_bitmap_byte :: (input: string, bitmap: *[4] u64, start_index: int) -> int #no_abc {
    cursor := start_index;
    count := input.count;
    while cursor < count {
        byte_value := input.data[cursor];
        word := bitmap.*[byte_value >> 6];
        if (word & ((cast(u64) 1) << (byte_value & 63))) != 0 return cursor;
        cursor += 1;
    }
    return -1;
}

find_teddy_simd :: (input: string, prefilter: *RegExp_Prefilter, start_index: int) -> found: bool, match_start: int, match_end: int #no_abc {
    cursor := start_index;
    count := input.count;
    if count - cursor < prefilter.teddy_minimum_length return false, 0, 0;

    #if CPU == .X64 {
        if prefilter.teddy_enabled && count - cursor >= 16 {
            low_mask_pointer := prefilter.teddy_low_masks.data;
            high_mask_pointer := prefilter.teddy_high_masks.data;
            nibble_mask_value: u32 = 0x0F;
            #asm {
                movdqu.x    low_table:, [low_mask_pointer];
                movdqu.x    high_table:, [high_mask_pointer];
                movd        nibble_mask:, nibble_mask_value;
                punpcklbw.x nibble_mask, nibble_mask;
                punpcklwd.x nibble_mask, nibble_mask;
                pshufd.x    nibble_mask, nibble_mask, 0;
            }

            while count - cursor >= 16 {
                pointer := input.data + cursor;
                mask: u32 = ---;
                #asm {
                    movdqu.x   chunk:, [pointer];
                    movdqu.x   high_chunk:, chunk;
                    pand.x     chunk, nibble_mask;
                    psrlw.x    high_chunk, 4;
                    pand.x     high_chunk, nibble_mask;
                    movdqu.x   low_result:, low_table;
                    pshufb.x   low_result, chunk;
                    movdqu.x   high_result:, high_table;
                    pshufb.x   high_result, high_chunk;
                    pand.x     low_result, high_result;
                    pxor.x     zeroes:, zeroes;
                    pcmpeqb.x  low_result, zeroes;
                    pmovmskb.x mask, low_result;
                }
                mask = (~mask) & 0xFFFF;

                while mask != 0 {
                    bit_offset: u32 = ---;
                    #asm {
                        bsf.d bit_offset, mask;
                    }
                    candidate := cursor + cast(int) bit_offset;
                    matched, match_start, match_end := match_literal_set_at(prefilter.literals, input, candidate);
                    if matched return true, match_start, match_end;
                    mask &= mask - 1;
                }

                cursor += 16;
            }
        }
    }

    while cursor < count {
        byte_value := input.data[cursor];
        bucket_mask := prefilter.teddy_low_masks[byte_value & 0x0F] & prefilter.teddy_high_masks[byte_value >> 4];
        if bucket_mask != 0 {
            matched, match_start, match_end := match_literal_set_at(prefilter.literals, input, cursor);
            if matched return true, match_start, match_end;
        }
        cursor += 1;
    }

    return false, 0, 0;
}

match_literal_set_at :: (literals: [] string, input: string, position: int) -> found: bool, match_start: int, match_end: int #no_abc {
    remaining := input.count - position;
    for literals {
        if it.count <= remaining && (it.count == 0 || memcmp(input.data + position, it.data, it.count) == 0) {
            return true, position, position + it.count;
        }
    }
    return false, 0, 0;
}

RegExp_Prefilter_Kind :: enum u8 {
    NONE;
    EXACT_LITERAL;
    EXACT_LITERAL_SET;
    PREFIX_LITERAL;
    INNER_LITERAL;
    FIRST_BYTE;
    FIRST_TWO_BYTES;
    FIRST_THREE_BYTES;
    FIRST_BYTE_BITMAP;
}

RegExp_Prefilter :: struct {
    kind: RegExp_Prefilter_Kind;
    literal: string;
    inner_minimum_offset: int;
    first_bytes: [3] u8;
    first_byte_bitmap: [4] u64;
    literals: [] string;
    teddy_low_masks: [16] u8;
    teddy_high_masks: [16] u8;
    teddy_bucket_count: int;
    teddy_minimum_length: int;
    teddy_buckets: [8] [] int;
    teddy_enabled: bool;
}
