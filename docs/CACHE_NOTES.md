# Cache Subsystem

## Instruction Cache

`rtl/cache/m3_instruction_cache.v` is a read-only, direct-mapped instruction
cache. The default geometry is 16 lines of four 32-bit words, giving 256 bytes
of storage and 16-byte lines.

On a cacheable miss, the complete line is fetched sequentially from the
memory-side request/ready interface. The destination line is invalidated when
the fill starts, so a fill error cannot leave a mixture of old and new words
visible as a hit. An invalidation that overlaps a fill restarts the fill from
word 0. The cache keeps an already-issued memory request asserted until its
current response arrives, discards that response when invalidated, and only
then starts the fresh word-0 request. Non-cacheable requests bypass the array.
`invalidate_all` and address-based line invalidation clear valid bits.

## Data Cache

`rtl/cache/m3_data_cache.v` adds write-through data caching:

- cacheable reads allocate on miss;
- cacheable writes update a matching line only after a successful memory write
  response (`mem_ready && !mem_error`);
- writes always go to memory;
- byte write strobes update only the selected bytes;
- device/non-cacheable traffic bypasses the cache; and
- no write allocation or dirty eviction is required.

Both modules implement the same CPU-side and memory-side request/completion
handshake:

```text
req is held until ready or error;
address, write data, and strobes remain stable while outstanding;
read data is valid only with ready.
```

The SoC wrapper invalidates matching instruction-cache lines after successful
data writes, providing the required point-of-unification behavior for
self-modifying code.

## Cache Controls

The core exposes cacheability attributes from the MPU/default map:

- `instr_cacheable`
- `data_cacheable`
- `data_bufferable`
- `data_shareable`

The integrated SoC enables caches from CCR.IC and CCR.DC. Both are disabled at
reset, as required by ARMv7-M.

The caches are direct-mapped with no associativity or replacement choice.
The data cache has no write allocation or dirty-line eviction. The SoC has no
multi-master coherence protocol; it provides single-core coherence by
invalidating the instruction-cache line addressed by each successful CPU data
write.

## Tests

- `sim/cache/tb_m3_instruction_cache.v`
- `sim/cache/tb_m3_data_cache.v`
- `sim/tb_m3_soc.v` with `tests/soc_cache_axi_apb.hex`
- `sim/tb_m3_soc_coherence.v` with `tests/soc_cache_coherence.hex`

The standalone coverage includes fill, hit, bypass, wait states, invalidation,
line crossing, write-through, partial byte writes, mid-fill error recovery,
overlapping instruction-fill invalidation, and write-response error handling.
The directed error tests verify that no partially filled line becomes a false
hit and that a write response asserting both ready and error does not update
the cached line. The SoC benches verify cache hits while using AXI memory/APB
peripherals and verify data-cache write-through plus instruction-line
invalidation for shared-memory self-modifying code.

