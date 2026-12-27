module SPIRV
  # The opcodes `Module` interprets. Others are kept as raw `Instruction`s.
  enum Op : UInt16
    Nop               =   0
    Source            =   3
    Name              =   5
    MemberName        =   6
    Line              =   8
    Extension         =  10
    ExtInstImport     =  11
    ExtInst           =  12
    MemoryModel       =  14
    EntryPoint        =  15
    ExecutionMode     =  16
    Capability        =  17
    TypeVoid          =  19
    TypeBool          =  20
    TypeInt           =  21
    TypeFloat         =  22
    TypeVector        =  23
    TypeMatrix        =  24
    TypeImage         =  25
    TypeSampler       =  26
    TypeSampledImage  =  27
    TypeArray         =  28
    TypeRuntimeArray  =  29
    TypeStruct        =  30
    TypePointer       =  32
    TypeFunction      =  33
    Constant          =  43
    ConstantComposite =  44
    Function          =  54
    FunctionParameter =  55
    FunctionEnd       =  56
    FunctionCall      =  57
    Variable          =  59
    Load              =  61
    Store             =  62
    AccessChain       =  65
    Decorate          =  71
    MemberDecorate    =  72
    LoopMerge         = 246
    Label             = 248
    Branch            = 249
    BranchConditional = 250
    Switch            = 251
    Return            = 253

    ImageSampleImplicitLod       =  87
    ImageRead                    =  98
    ImageWrite                   =  99
    ImageSparseSampleImplicitLod = 305
    ImageSparseDrefGather        = 315
    NoLine                       = 317
    ImageSparseRead              = 320

    # Whether this opcode declares a type (`OpTypeVoid` through `OpTypeFunction`).
    def type_declaration? : Bool
      TypeVoid.value <= value <= TypeFunction.value
    end
  end

  # A shader stage.
  enum ExecutionModel : UInt32
    Vertex                 = 0
    TessellationControl    = 1
    TessellationEvaluation = 2
    Geometry               = 3
    Fragment               = 4
    GLCompute              = 5
    Kernel                 = 6
  end

  enum StorageClass : UInt32
    UniformConstant =  0
    Input           =  1
    Uniform         =  2
    Output          =  3
    Workgroup       =  4
    CrossWorkgroup  =  5
    Private         =  6
    Function        =  7
    Generic         =  8
    PushConstant    =  9
    AtomicCounter   = 10
    Image           = 11
    StorageBuffer   = 12
  end

  enum Decoration : UInt32
    Block         =  2
    BufferBlock   =  3
    RowMajor      =  4
    ColMajor      =  5
    ArrayStride   =  6
    MatrixStride  =  7
    BuiltIn       = 11
    Flat          = 14
    Location      = 30
    Component     = 31
    Binding       = 33
    DescriptorSet = 34
    Offset        = 35
  end

  enum BuiltIn : UInt32
    Position      =    0
    PointSize     =    1
    ClipDistance  =    3
    CullDistance  =    4
    VertexId      =    5
    InstanceId    =    6
    FragCoord     =   15
    PointCoord    =   16
    FrontFacing   =   17
    FragDepth     =   22
    VertexIndex   =   42
    InstanceIndex =   43
    BaseVertex    = 4424
    BaseInstance  = 4425
    DrawIndex     = 4426
  end

  enum Dim : UInt32
    D1          = 0
    D2          = 1
    D3          = 2
    Cube        = 3
    Rect        = 4
    Buffer      = 5
    SubpassData = 6
  end
end
