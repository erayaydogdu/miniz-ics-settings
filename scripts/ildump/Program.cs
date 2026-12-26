using System.Reflection.Emit;
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;
// Reads metadata and IL bytes only; never loads or runs the target assembly.
var pe = new PEReader(File.OpenRead(args[0]));
var md = pe.GetMetadataReader();
var ops = typeof(OpCodes).GetFields().Select(f => (OpCode)f.GetValue(null)).ToDictionary(o => (ushort)o.Value);
string S(StringHandle h) => md.GetString(h);
string Name(int token) {
  var h = MetadataTokens.EntityHandle(token);
  switch (h.Kind) {
    case HandleKind.MethodDefinition: { var m = md.GetMethodDefinition((MethodDefinitionHandle)h); return S(md.GetTypeDefinition(m.GetDeclaringType()).Name) + "::" + S(m.Name); }
    case HandleKind.FieldDefinition: { var f = md.GetFieldDefinition((FieldDefinitionHandle)h); return S(md.GetTypeDefinition(f.GetDeclaringType()).Name) + "::" + S(f.Name); }
    case HandleKind.MemberReference: { var r = md.GetMemberReference((MemberReferenceHandle)h); var p = r.Parent.Kind == HandleKind.TypeReference ? S(md.GetTypeReference((TypeReferenceHandle)r.Parent).Name) : r.Parent.Kind.ToString(); return p + "::" + S(r.Name); }
    case HandleKind.TypeReference: return S(md.GetTypeReference((TypeReferenceHandle)h).Name);
    case HandleKind.TypeDefinition: return S(md.GetTypeDefinition((TypeDefinitionHandle)h).Name);
    default: return "0x" + token.ToString("X8");
  }
}
foreach (var th in md.TypeDefinitions) {
  var t = md.GetTypeDefinition(th);
  Console.WriteLine($"\n=== TYPE {S(t.Namespace)}.{S(t.Name)}");
  foreach (var mh in t.GetMethods()) {
    var m = md.GetMethodDefinition(mh);
    Console.WriteLine($"--- {S(t.Name)}::{S(m.Name)}");
    if (m.RelativeVirtualAddress == 0) continue;
    var il = pe.GetMethodBody(m.RelativeVirtualAddress).GetILReader();
    while (il.RemainingBytes > 0) {
      int at = il.Offset; ushort v = il.ReadByte(); if (v == 0xFE) v = (ushort)(0xFE00 | il.ReadByte());
      var o = ops[v]; string a = "";
      switch (o.OperandType) {
        case OperandType.InlineNone: break;
        case OperandType.ShortInlineBrTarget: { var d = il.ReadSByte(); a = $"L{il.Offset + d:X4}"; break; }
        case OperandType.InlineBrTarget: { var d = il.ReadInt32(); a = $"L{il.Offset + d:X4}"; break; }
        case OperandType.ShortInlineI: a = il.ReadSByte().ToString(); break;
        case OperandType.ShortInlineVar: a = il.ReadByte().ToString(); break;
        case OperandType.InlineVar: a = il.ReadUInt16().ToString(); break;
        case OperandType.InlineI: a = il.ReadInt32().ToString(); break;
        case OperandType.InlineI8: a = il.ReadInt64().ToString(); break;
        case OperandType.ShortInlineR: a = il.ReadSingle().ToString(); break;
        case OperandType.InlineR: a = il.ReadDouble().ToString(); break;
        case OperandType.InlineString: a = "\"" + md.GetUserString(MetadataTokens.UserStringHandle(il.ReadInt32() & 0xFFFFFF)) + "\""; break;
        case OperandType.InlineSwitch: { int n = il.ReadInt32(); var d = new int[n]; for (int i = 0; i < n; i++) d[i] = il.ReadInt32(); a = string.Join(",", d.Select(x => $"L{il.Offset + x:X4}")); break; }
        default: a = Name(il.ReadInt32()); break;
      }
      Console.WriteLine($"L{at:X4}: {o.Name} {a}");
    }
  }
}
