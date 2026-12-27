# SPIR-V for Crystal

`require "spirv"` reads SPIR-V binary modules in pure Crystal, with no native dependency. It decodes the instruction stream and reflects what shader tooling needs: entry points and their interface variables (locations and built-ins), descriptor sets and bindings, and uniform block layouts with member names, offsets, sizes and strides. `SPIRV::Assembler` writes modules word by word, which is handy for exact test fixtures.

## Installation

```yaml
dependencies:
  spirv:
    github: garnet-engine/spirv.cr
```

## Usage

```crystal
require "spirv"

mod = SPIRV::Module.parse(File.open("mesh3d.frag.spv", "rb", &.getb_to_end))
entry = mod.entry_points.first           # name, execution model, interface IDs
mod.inputs(entry).map(&.location)        # => [0, 1, 2, nil, nil] (built-ins have no location)
draw = mod.resources.find!(&.name.==("draw"))
draw.kind                                # => SPIRV::Resource::Kind::UniformBlock
draw.binding                             # => 2
block = mod.block(draw.type.id)
block.size                               # => 12272
block.members.first.offset               # => 0
```

- `Module.parse(bytes)` raises `SPIRV::Error` for a bad header, a zero word count or an instruction that runs past the end.
- `#inputs`/`#outputs(entry)` order variables by location; built-ins follow, with `#builtin` set.
- `#resources` covers uniform and storage blocks, push constants, images, samplers and combined image-samplers, ordered by set and binding.
- `#block(type_id)` computes member sizes from `Offset`, `ArrayStride`, `MatrixStride` and `RowMajor`/`ColMajor`, including nested structs.
- `#type_name(type)` gives readable names such as `float4x4`, `float4[23]` and `sampler2D`.
- `#name`, `#member_name`, `#decoration`, `#member_decoration` and `#constant` expose the underlying tables; `#instructions` keeps every instruction.

## Static instruction counts

```crystal
stats = mod.instruction_stats(entry)
stats.total
stats.count(SPIRV::Op::Load)
stats.image_reads
stats.image_writes
stats.branches
stats.loops
```

Each entry includes all blocks of every function reachable through direct calls. Each function body counts once, even if called repeatedly. Each call site counts as an instruction. The raw `histogram` uses numeric opcodes and includes unknown operations. Function delimiters, parameters, labels, no-ops, line markers and debug or nonsemantic extension instructions are excluded.

`image_reads` counts core samples, fetches, gathers and reads including sparse forms. Queries are excluded. `image_writes` counts `OpImageWrite`. Branches count conditional branches and switches, and loops count structured loop merges. These are static SPIR-V counts. Runtime branch choices, loop iterations and driver optimizations can change the work performed by the GPU.

The reader trusts the module's structure beyond those checks. Validate untrusted SPIR-V before relying on its semantics.

## Development

```sh
crystal spec
crystal tool format --check src spec
ameba
```

The specs assemble their own modules, so they need no shader compiler.

## License

MIT. See [LICENSE](LICENSE).
