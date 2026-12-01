module SPIRV
  # One instruction: its opcode and operand words.
  record Instruction, opcode : UInt16, operands : Slice(UInt32) do
    # The opcode as an `Op`, or nil for opcodes this library does not name.
    def op : Op?
      Op.from_value?(opcode)
    end
  end

  # A type declaration. Which fields apply depends on `#kind`.
  class Type
    enum Kind
      Void
      Bool
      Int
      Float
      Vector
      Matrix
      Image
      Sampler
      SampledImage
      Array
      RuntimeArray
      Struct
      Pointer
      Function
    end

    getter id : UInt32, kind : Kind
    # Bit width of an `Int` or `Float`.
    getter width : UInt32 = 0
    getter? signed : Bool = false
    # The element type: a vector's component, a matrix's column, an array's
    # element, a pointer's pointee, a sampled image's image or an image's sampled type.
    getter element : UInt32 = 0
    # A vector's component count or a matrix's column count.
    getter count : UInt32 = 0
    # The ID of an array's length constant.
    getter length_id : UInt32 = 0
    # A struct's member type IDs.
    getter members : Array(UInt32) = [] of UInt32
    getter storage_class : StorageClass = StorageClass::Function
    getter dim : Dim = Dim::D2
    getter depth : UInt32 = 0
    getter? arrayed : Bool = false
    getter? multisampled : Bool = false
    # 1 for an image used with a sampler, 2 for a storage image.
    getter sampled : UInt32 = 0

    def initialize(@id, @kind, *, @width = 0_u32, @signed = false, @element = 0_u32, @count = 0_u32,
                   @length_id = 0_u32, @members = [] of UInt32, @storage_class = StorageClass::Function,
                   @dim = Dim::D2, @depth = 0_u32, @arrayed = false, @multisampled = false, @sampled = 0_u32)
    end
  end

  # An entry point and the IDs of the variables it declares as its interface.
  record EntryPoint, name : String, model : ExecutionModel, function : UInt32, interface : Array(UInt32)

  # A module-scope variable.
  record Variable, id : UInt32, type_id : UInt32, storage_class : StorageClass, name : String

  # A stage input or output.
  record Interface, id : UInt32, name : String, type : Type, location : UInt32?, builtin : BuiltIn?

  # A bound resource: a uniform or storage block, image, sampler or combined image-sampler.
  record Resource, id : UInt32, name : String, kind : Kind, set : UInt32, binding : UInt32?, type : Type do
    enum Kind
      UniformBlock
      StorageBlock
      PushConstant
      SampledImage
      Image
      StorageImage
      Sampler
    end
  end

  # One member of a block, with its explicit layout.
  record Member, name : String, type : Type, offset : UInt32, size : UInt32,
    array_stride : UInt32?, matrix_stride : UInt32?, row_major : Bool

  # A struct type's explicit layout.
  record Block, id : UInt32, name : String, size : UInt32, members : Array(Member)

  # A decoded SPIR-V module.
  class Module
    getter version : Tuple(UInt8, UInt8)
    getter generator : UInt32
    getter bound : UInt32
    getter instructions : Array(Instruction)
    getter entry_points = [] of EntryPoint
    getter variables = [] of Variable
    @names = {} of UInt32 => String
    @member_names = {} of Tuple(UInt32, UInt32) => String
    @decorations = {} of UInt32 => Hash(Decoration, Array(UInt32))
    @member_decorations = {} of Tuple(UInt32, UInt32) => Hash(Decoration, Array(UInt32))
    @types = {} of UInt32 => Type
    @constants = {} of UInt32 => UInt64

    # Decodes *bytes*, a little-endian SPIR-V module.
    def self.parse(bytes : Bytes) : self
      unless bytes.size >= 20 && bytes.size % 4 == 0
        raise Error.new("SPIR-V must be at least 20 bytes and a whole number of words, not #{bytes.size} bytes")
      end
      words = Slice(UInt32).new(bytes.size // 4) { |index| IO::ByteFormat::LittleEndian.decode(UInt32, bytes[index * 4, 4]) }
      new(words)
    end

    def initialize(words : Slice(UInt32))
      raise Error.new("Not a little-endian SPIR-V module (magic 0x#{words[0]?.try(&.to_s(16))})") unless words[0]? == MAGIC
      raise Error.new("Truncated SPIR-V header") if words.size < 5
      @version = {((words[1] >> 16) & 0xff).to_u8, ((words[1] >> 8) & 0xff).to_u8}
      @generator = words[2]
      @bound = words[3]
      @instructions = [] of Instruction
      position = 5
      while position < words.size
        word = words[position]
        count = (word >> 16).to_i
        opcode = (word & 0xffff).to_u16
        raise Error.new("Instruction at word #{position} has a zero word count") if count == 0
        raise Error.new("Instruction at word #{position} runs past the end of the module") if position + count > words.size
        @instructions << Instruction.new(opcode, words[position + 1, count - 1])
        position += count
      end
      @instructions.each { |instruction| interpret(instruction) }
    end

    # The debug name of *id*, empty when it has none.
    def name(id : UInt32) : String
      @names[id]? || ""
    end

    # The debug name of member *index* of struct *id*.
    def member_name(id : UInt32, index : Int) : String
      @member_names[{id, index.to_u32}]? || ""
    end

    # The operands of *decoration* on *id*, or nil when absent.
    def decoration(id : UInt32, decoration : Decoration) : Array(UInt32)?
      @decorations[id]?.try(&.[decoration]?)
    end

    # The operands of *decoration* on member *index* of struct *id*.
    def member_decoration(id : UInt32, index : Int, decoration : Decoration) : Array(UInt32)?
      @member_decorations[{id, index.to_u32}]?.try(&.[decoration]?)
    end

    def type(id : UInt32) : Type
      @types[id]? || raise Error.new("No type with ID #{id}")
    end

    def type?(id : UInt32) : Type?
      @types[id]?
    end

    # The value of the integer constant *id*.
    def constant(id : UInt32) : UInt64
      @constants[id]? || raise Error.new("No integer constant with ID #{id}")
    end

    # The type a variable points to.
    def pointee(variable : Variable) : Type
      pointer = type(variable.type_id)
      raise Error.new("Variable #{variable.id} does not have a pointer type") unless pointer.kind.pointer?
      type(pointer.element)
    end

    def variable(id : UInt32) : Variable
      @variables.find(&.id.==(id)) || raise Error.new("No module-scope variable with ID #{id}")
    end

    # The stage inputs of *entry*, built-ins included, ordered by location.
    def inputs(entry : EntryPoint) : Array(Interface)
      interface(entry, StorageClass::Input)
    end

    # The stage outputs of *entry*, built-ins included, ordered by location.
    def outputs(entry : EntryPoint) : Array(Interface)
      interface(entry, StorageClass::Output)
    end

    private def interface(entry : EntryPoint, storage : StorageClass) : Array(Interface)
      entry.interface.compact_map do |id|
        variable = @variables.find(&.id.==(id))
        next unless variable && variable.storage_class == storage
        location = decoration(id, Decoration::Location).try(&.first)
        builtin = decoration(id, Decoration::BuiltIn).try { |operands| BuiltIn.from_value?(operands.first) }
        pointee = pointee(variable)
        # Built-ins declared as a block (gl_PerVertex) carry the decoration on members.
        if builtin.nil? && pointee.kind.struct?
          builtin = member_decoration(pointee.id, 0, Decoration::BuiltIn).try { |operands| BuiltIn.from_value?(operands.first) }
        end
        Interface.new(id, variable.name, pointee, location, builtin)
      end.sort_by! { |item| {item.location || UInt32::MAX, item.id} }
    end

    # Every module-scope resource, ordered by set then binding.
    def resources : Array(Resource)
      @variables.compact_map do |variable|
        pointee = pointee(variable)
        next unless kind = resource_kind(variable.storage_class, element_of(pointee))
        set = decoration(variable.id, Decoration::DescriptorSet).try(&.first) || 0_u32
        binding = decoration(variable.id, Decoration::Binding).try(&.first)
        Resource.new(variable.id, variable.name, kind, set, binding, pointee)
      end.sort_by! { |resource| {resource.set, resource.binding || UInt32::MAX, resource.id} }
    end

    # The innermost element of an array of resources, or *type* itself.
    private def element_of(type : Type) : Type
      while type.kind.array? || type.kind.runtime_array?
        type = type(type.element)
      end
      type
    end

    private def resource_kind(storage : StorageClass, base : Type) : Resource::Kind?
      case storage
      when .uniform?
        decoration(base.id, Decoration::BufferBlock) ? Resource::Kind::StorageBlock : Resource::Kind::UniformBlock
      when .storage_buffer?   then Resource::Kind::StorageBlock
      when .push_constant?    then Resource::Kind::PushConstant
      when .uniform_constant? then opaque_kind(base)
      end
    end

    private def opaque_kind(base : Type) : Resource::Kind?
      case base.kind
      when .sampled_image? then Resource::Kind::SampledImage
      when .sampler?       then Resource::Kind::Sampler
      when .image?         then base.sampled == 2 ? Resource::Kind::StorageImage : Resource::Kind::Image
      end
    end

    # The explicit layout of struct type *id*, such as a uniform block.
    def block(id : UInt32) : Block
      struct_type = type(id)
      raise Error.new("Type #{id} is not a struct") unless struct_type.kind.struct?
      members = struct_type.members.map_with_index do |member_id, index|
        offset = member_decoration(id, index, Decoration::Offset).try(&.first) ||
                 raise Error.new("Member #{index} of struct #{name(id)} (#{id}) has no Offset decoration")
        member_type = type(member_id)
        array_stride = member_type.kind.array? || member_type.kind.runtime_array? ? decoration(member_id, Decoration::ArrayStride).try(&.first) : nil
        matrix_stride = member_decoration(id, index, Decoration::MatrixStride).try(&.first)
        row_major = !member_decoration(id, index, Decoration::RowMajor).nil?
        Member.new(member_name(id, index), member_type, offset,
          size_of(member_type, array_stride, matrix_stride, row_major), array_stride, matrix_stride, row_major)
      end
      size = members.max_of? { |member| member.offset + member.size } || 0_u32
      Block.new(id, name(id), size, members)
    end

    # The size in bytes a member of *type* occupies, given its layout decorations.
    private def size_of(type : Type, array_stride : UInt32?, matrix_stride : UInt32?, row_major : Bool) : UInt32
      case type.kind
      when .bool?, .int?, .float?
        type.width == 0 ? 4_u32 : type.width // 8
      when .vector?
        type.count * size_of(type(type.element), nil, nil, false)
      when .matrix?
        matrix_size(type, matrix_stride, row_major)
      when .array?
        stride = array_stride || raise Error.new("Array type #{type.id} needs an ArrayStride")
        stride * constant(type.length_id).to_u32
      when .runtime_array?
        0_u32
      when .struct?
        block(type.id).size
      else
        raise Error.new("Type #{type.id} (#{type.kind}) has no size in a block")
      end
    end

    # A column-major matrix spans one stride per column but the last, which
    # holds only its components; row-major swaps the roles.
    private def matrix_size(type : Type, matrix_stride : UInt32?, row_major : Bool) : UInt32
      column = type(type.element)
      stride = matrix_stride || raise Error.new("Matrix type #{type.id} needs a MatrixStride")
      major = row_major ? column.count : type.count
      minor = row_major ? type.count : column.count
      stride * (major - 1) + minor * size_of(type(column.element), nil, nil, false)
    end

    # A readable name for *type*, such as `float4`, `float4x4` or `float4[23]`.
    def type_name(type : Type) : String
      case type.kind
      when .void?, .bool?, .int?, .float?               then scalar_name(type)
      when .vector?, .matrix?, .array?, .runtime_array? then composite_name(type)
      when .sampled_image?, .image?, .sampler?          then opaque_name(type)
      when .struct?                                     then name(type.id).empty? ? "struct" : name(type.id)
      when .pointer?                                    then "#{type_name(type(type.element))}*"
      else                                                   type.kind.to_s.downcase
      end
    end

    private def composite_name(type : Type) : String
      case type.kind
      when .vector? then "#{type_name(type(type.element))}#{type.count}"
      when .matrix?
        column = type(type.element)
        "#{type_name(type(column.element))}#{column.count}x#{type.count}"
      when .array? then "#{type_name(type(type.element))}[#{constant(type.length_id)}]"
      else              "#{type_name(type(type.element))}[]"
      end
    end

    private def opaque_name(type : Type) : String
      case type.kind
      when .sampled_image? then "sampler#{dimension(type(type.element))}"
      when .image?         then "texture#{dimension(type)}"
      else                      "sampler"
      end
    end

    private def scalar_name(type : Type) : String
      case type.kind
      when .void? then "void"
      when .bool? then "bool"
      when .int?  then type.signed? ? "int" : "uint"
      else             type.width == 64 ? "double" : (type.width == 16 ? "half" : "float")
      end
    end

    private def dimension(image : Type) : String
      base = case image.dim
             when .d1?   then "1D"
             when .d2?   then "2D"
             when .d3?   then "3D"
             when .cube? then "Cube"
             else             image.dim.to_s
             end
      image.arrayed? ? "#{base}Array" : base
    end

    private def interpret(instruction : Instruction) : Nil
      return unless op = instruction.op
      operands = instruction.operands
      case op
      when .name?, .member_name?, .entry_point? then interpret_debug(op, operands)
      when .decorate?, .member_decorate?        then interpret_decoration(op, operands)
      when .constant?                           then interpret_constant(operands)
      when .variable?                           then interpret_variable(operands)
      when .type_pointer?, .type_image?         then interpret_resource_type(op, operands)
      when .type_vector?, .type_matrix?, .type_array?, .type_runtime_array?, .type_struct?
        interpret_composite_type(op, operands)
      else
        interpret_type(op, operands) if op.type_declaration?
      end
    end

    private def interpret_debug(op : Op, operands : Slice(UInt32)) : Nil
      case op
      when .name?
        @names[operands[0]] = SPIRV.string(operands, 1)
      when .member_name?
        @member_names[{operands[0], operands[1]}] = SPIRV.string(operands, 2)
      else
        name = SPIRV.string(operands, 2)
        after = 2 + SPIRV.string_words(name)
        model = ExecutionModel.from_value?(operands[0]) || raise Error.new("Unknown execution model #{operands[0]}")
        @entry_points << EntryPoint.new(name, model, operands[1], operands[after..].to_a)
      end
    end

    private def interpret_decoration(op : Op, operands : Slice(UInt32)) : Nil
      if op.decorate?
        return unless decoration = Decoration.from_value?(operands[1])
        (@decorations[operands[0]] ||= {} of Decoration => Array(UInt32))[decoration] = operands[2..].to_a
      else
        return unless decoration = Decoration.from_value?(operands[2])
        (@member_decorations[{operands[0], operands[1]}] ||= {} of Decoration => Array(UInt32))[decoration] = operands[3..].to_a
      end
    end

    private def interpret_type(op : Op, operands : Slice(UInt32)) : Nil
      id = operands[0]
      case op
      when .type_void?          then add(Type.new(id, :void))
      when .type_bool?          then add(Type.new(id, :bool))
      when .type_int?           then add(Type.new(id, :int, width: operands[1], signed: operands[2] != 0))
      when .type_float?         then add(Type.new(id, :float, width: operands[1]))
      when .type_sampler?       then add(Type.new(id, :sampler))
      when .type_sampled_image? then add(Type.new(id, :sampled_image, element: operands[1]))
      when .type_function?      then add(Type.new(id, :function, element: operands[1]))
      end
    end

    private def interpret_composite_type(op : Op, operands : Slice(UInt32)) : Nil
      id = operands[0]
      case op
      when .type_vector?        then add(Type.new(id, :vector, element: operands[1], count: operands[2]))
      when .type_matrix?        then add(Type.new(id, :matrix, element: operands[1], count: operands[2]))
      when .type_array?         then add(Type.new(id, :array, element: operands[1], length_id: operands[2]))
      when .type_runtime_array? then add(Type.new(id, :runtime_array, element: operands[1]))
      else                           add(Type.new(id, :struct, members: operands[1..].to_a))
      end
    end

    private def interpret_resource_type(op : Op, operands : Slice(UInt32)) : Nil
      if op.type_pointer?
        storage = StorageClass.from_value?(operands[1]) || raise Error.new("Unknown storage class #{operands[1]}")
        add(Type.new(operands[0], :pointer, storage_class: storage, element: operands[2]))
      else
        dim = Dim.from_value?(operands[2]) || raise Error.new("Unknown image dimension #{operands[2]}")
        add(Type.new(operands[0], :image, element: operands[1], dim: dim, depth: operands[3],
          arrayed: operands[4] != 0, multisampled: operands[5] != 0, sampled: operands[6]))
      end
    end

    # Records integer constants, which size arrays. Operands: result type,
    # result ID, value words (low word first).
    private def interpret_constant(operands : Slice(UInt32)) : Nil
      return unless (scalar = @types[operands[0]]?) && scalar.kind.int?
      value = operands[2].to_u64
      value |= operands[3].to_u64 << 32 if operands.size > 3
      @constants[operands[1]] = value
    end

    private def interpret_variable(operands : Slice(UInt32)) : Nil
      storage = StorageClass.from_value?(operands[2]) || raise Error.new("Unknown storage class #{operands[2]}")
      @variables << Variable.new(operands[1], operands[0], storage, name(operands[1])) unless storage.function?
    end

    private def add(type : Type) : Nil
      @types[type.id] = type
    end
  end

  # Decodes the null-terminated UTF-8 literal string starting at operand *from*.
  def self.string(operands : Slice(UInt32), from : Int) : String
    bytes = IO::Memory.new
    (from...operands.size).each do |index|
      word = operands[index]
      4.times do |shift|
        byte = ((word >> (shift * 8)) & 0xff).to_u8
        return bytes.to_s if byte == 0
        bytes.write_byte(byte)
      end
    end
    raise Error.new("Unterminated SPIR-V literal string")
  end

  # The words a literal string occupies, its terminator included.
  def self.string_words(text : String) : Int32
    text.bytesize // 4 + 1
  end
end
