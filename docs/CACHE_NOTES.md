# Cache Subsystem

## Organization

`rtl/cache/m3_instruction_cache.v` and `rtl/cache/m3_data_cache.v` are
two-way set-associative caches with 16-byte lines and true LRU replacement.
`INDEX_BITS` sets the number of sets; the default 16-set configuration has 32
lines, 128 words, and 512 bytes of data storage per cache.

The Zynq bootloader reads boot RAM word `0x00000FF8` and applies it to
`CCR.IC` before entering the application (`1` enables I-cache, `0` bypasses
it). The boot RAM initializer fills this word with `1`. While running, DAP can
update it with `tools/dap_set_icache.py enabled|disabled` followed by a reset.
When bypassed, each request uses a direct single-beat AHB transfer instead of
allocating a 16-byte cache line. The W25Q64 engine's single 16-byte line
buffer can still serve repeated words within one line, but transitions to
another line pay the full XIP fill; the measured cache-on/off comparison is in
[`PI50_PERFORMANCE.md`](PI50_PERFORMANCE.md).

The instruction cache is read-only and allocates cacheable lines on a miss.
The data cache supports write-back write-allocate and write-through operation.
Non-cacheable accesses and accesses performed while the cache is disabled
bypass storage.

## Burst Bus Contract

Both caches use the shared held-burst interface:

```text
burst_req
burst_addr
burst_we
burst_len[3:0]          // AXI AxLEN encoding: beats - 1
burst_wdata[127:0]
burst_wstrb[15:0]
burst_rdata[127:0]
burst_ready
burst_error
```

A line fill or dirty writeback is one four-beat command with `burst_len = 3`.
`burst_rdata` places the lowest-addressed beat in `[31:0]`. A direct
non-cacheable or bypass access is one beat with `burst_len = 0` and uses the
low word/strobes. The command fields remain stable while the command is
outstanding. `burst_error` terminates the command and takes precedence over a
simultaneous `burst_ready`.

The cache deasserts `burst_req` for a clock boundary before starting another
command. A dirty replacement therefore appears as a complete writeback burst
followed by a separate fill burst.

## Instruction Cache

The instruction cache allocates a complete line on a cacheable miss. A fill is
installed only after a successful burst response, so an errored or incomplete
fill cannot publish partial line data. Two different tags can reside in one
set; a third conflicting line replaces the least-recently-used way.

The maintenance port is:

```text
maint_req
maint_op[1:0]
maint_all
maint_addr[31:0]
maint_ready
maint_error
```

`maint_op` is `00` for clean, `01` for invalidate, and `10` for
clean-invalidate. Clean is a successful no-op for the instruction cache.
Invalidate and clean-invalidate clear either the addressed matching line or
the complete tag array.

## Data Cache

`write_policy = 1` selects write-back. A write-back read or write miss selects
the invalid way first, then the LRU way. If the victim is dirty, its complete
line is written back before the replacement fill. A write miss then merges the
CPU write into the fill and marks the new line dirty.

A write-back write hit updates the selected bytes and sets the dirty bit
without issuing a bus command. A later clean or conflict eviction writes the
complete line to memory.

`write_policy = 0` selects write-through. A write hit issues a one-beat bus
write, then updates the cached bytes only after success. A write-through miss
bypasses without allocating. Non-cacheable writes always bypass.

The data-cache maintenance port has the same request/response handshake and
operation encoding as the instruction cache:

- clean writes back addressed or all dirty lines but keeps them valid;
- invalidate discards addressed or all lines without a writeback; and
- clean-invalidate writes back dirty lines first and invalidates only after
  the selected clean operation succeeds.

An eviction or maintenance writeback error leaves the dirty victim valid and
dirty. A fill error leaves the previous resident line coherent and installs
no replacement. Thus bus errors never create a false-valid or partially valid
line.

## Maintenance Arbitration

The cache accepts maintenance only at an idle boundary. When a maintenance
request and CPU request are presented together, maintenance has priority.
The requester must hold `maint_req` until `maint_ready` or `maint_error`.
Maintenance is therefore serialized with fills and writebacks, which keeps
line state deterministic for this educational implementation.

## Integration Status

`cortex_m3_soc.v` connects both caches through their held `burst_*`
interfaces. Instruction-cache traffic uses its own full AXI4 INCR-burst master.
Data-cache traffic is split by address: the peripheral aperture
`0xE0040000-0xE00FFFFF` uses the one-beat APB burst adapter, while all other
data bursts use the data AXI4 master.

The core cacheability attributes remain `instr_cacheable` and
`data_cacheable`; `CCR.IC` and `CCR.DC` gate actual allocation and hits. The
MPU supplies default-map attributes even while its programmable regions are
disabled, so cache behavior is defined without enabling the MPU.

### Data write policy

The data cache selects WB write-allocate when an access is cacheable and
bufferable, and WT when it is cacheable but not bufferable. With default-map
attributes this gives:

- Code space (`0x00000000-0x1FFFFFFF`) is Normal write-through.
- SRAM (`0x20000000-0x3FFFFFFF`) is Normal write-back write-allocate.
- External RAM (`0x60000000-0x7FFFFFFF`) is Normal write-back write-allocate.
- RAM (`0x80000000-0x9FFFFFFF`) is Normal write-through.
- Peripheral, device, and system regions are non-cacheable; device/shared
  device and system spaces are instruction-XN.
- An enabled matching MPU region can override these attributes for its range.

The MPU enforces default-map XN on instruction accesses even when the MPU is
disabled and on privileged background accesses. APB accesses are always
non-allocating and therefore do not use either cache write policy.

### Ordered self-modifying-code coherence

A successful CPU data write outside the APB aperture starts a three-stage
sequence:

1. freeze CPU-side instruction- and data-cache requests and completions;
2. for a write-back line, issue a line `clean` and wait for successful
   writeback; and
3. invalidate the matching instruction-cache line.

The freeze starts in the cycle that accepts the CPU data-write completion and
continues until instruction invalidation completes. Gating both cache request
inputs and their CPU-facing ready/error responses prevents a stale instruction
from being served between data update and I-cache invalidation. This is an SoC
integration behavior, so the cache module ports remain unchanged.

Code and `0x8` write-through writes update backing memory first and then
invalidate the instruction line. SRAM and `0x6` write-back writes remain in
the data cache only at the CPU completion boundary, then the automatic line
clean makes the new bytes visible before the instruction line is invalidated.

If the data clean reports an error, the dirty line remains dirty and the SoC
does not invalidate the instruction line. Software-visible recovery therefore
does not expose old instruction bytes as if the clean had succeeded.

APB writes are explicitly excluded from this sequence: a peripheral write does
not clean a data line or invalidate an instruction line. Traffic on the
separate debug APB router is likewise outside CPU cache coherence.

### Processor reset

The board-level `reset_n` clears both architectural caches. Debug resets are
separate: `AIRCR.SYSRESETREQ` and `AIRCR.VECTRESET` start a processor reset
without asserting the board reset. The core exports that one-cycle reset
pulse, and the SoC applies it to the cache reset inputs so every valid line is
discarded before the first vector fetch. This is required for a DAP-updated
boot RAM image: debug writes bypass CPU cache coherence, and stale cached
instructions must not survive the following core reset.

### Flash-only instruction caching

`CACHE_FLASH_ONLY=1` adds an address gate ahead of the instruction cache. Only
the configured flash execute-in-place window remains cacheable; boot RAM and
system RAM are fetched directly on the AHB-Lite instruction path. This is the
Zynq-7020 configuration. It keeps the useful W25Q64 XIP cache while making the
small RAM regions immediately coherent with DAP writes. The data cache is
compiled out in that configuration.

### Maintenance handshake

The SoC drives the held `maint_*` handshake for the clean and invalidate steps.
The cache modules accept maintenance only at an idle boundary, and the SoC
holds the corresponding request until success or error. No cache-side pause
port was added; all ordering is enforced at the SoC request/response boundary.

## Standalone Tests

- `sim/cache/tb_m3_instruction_cache.v`
- `sim/cache/tb_m3_data_cache.v`

SoC integration coverage is in:

- `sim/tb_m3_soc.v`
- `sim/tb_m3_soc_coherence.v`
- `sim/tb_m3_soc_mpu_fault.v`
- `sim/tb_m3_soc_wb_sram.v`

Each bench contains its own held-burst memory responder and checks command
stability during wait states. The instruction-cache test covers full-line
fills, associativity and LRU conflict replacement, hits, bypasses, exact and
all-line invalidation, clean/clean-invalidate, and burst errors without false
valid lines.

The data-cache test covers write-back write hits with no bus traffic, dirty
eviction payload and ordering, dirty write misses, write-back write
allocation, write-through hits and misses, partial-line byte behavior,
line/all clean, invalidate, clean-invalidate, maintenance errors, and
read/fill/writeback bus errors.

The SoC write-back test starts from a clean SRAM line, performs a write hit,
checks that backing memory is still old while the line is dirty, and then
checks the automatic clean writeback and ordered I-cache invalidation. It also
performs a Code-region write-through update and refetch, and checks that an APB
write does not start the coherence sequence.
