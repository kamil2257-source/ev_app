import Foundation
import JavaScriptCore

@MainActor
enum RecordMerger {
    struct Result { var record: Record?; var conflict: Bool }
    static func merge(base: Record?, local: Record?, remote: Record?) throws -> Result {
        func object(_ record: Record?) throws -> Any {
            guard let record else { return NSNull() }
            return try JSONSerialization.jsonObject(with: JSONEncoder().encode(record))
        }
        guard let context = JSContext() else { throw CocoaError(.coderInvalidValue) }
        context.evaluateScript(program)
        guard context.exception == nil,
              let api = context.objectForKeyedSubscript("EVSyncMerge"),
              let function = api.objectForKeyedSubscript("mergeRecord"),
              let result = function.call(withArguments: [try object(base), try object(local), try object(remote)])?.toDictionary(),
              let conflict = result["conflict"] as? Bool else { throw CocoaError(.coderInvalidValue) }
        var record: Record?
        if let value = result["value"], !(value is NSNull) {
            record = try JSONDecoder().decode(Record.self, from: JSONSerialization.data(withJSONObject: value))
        }
        return Result(record: record, conflict: conflict)
    }
    static func equal(_ lhs: Record?, _ rhs: Record?) -> Bool {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(lhs)) == (try? encoder.encode(rhs))
    }
    // Both platforms use exactly the same, local merge program. User data is
    // passed as values; it is never interpolated into executable JavaScript.
    private static let program = #"""
(function(root,factory){const api=factory();if(typeof module==='object'&&module.exports)module.exports=api;else root.EVSyncMerge=api;})(globalThis,function(){
  'use strict';
  function canonical(value){if(value===undefined)return 'undefined';if(value===null||typeof value!=='object')return JSON.stringify(value);if(Array.isArray(value))return '['+value.map(canonical).join(',')+']';return '{'+Object.keys(value).sort().map(k=>JSON.stringify(k)+':'+canonical(value[k])).join(',')+'}';}
  const equal=(a,b)=>canonical(a)===canonical(b);
  function mergeRecord(base,local,remote){
    let conflict=false;
    function merge(b,l,r,key){
      if(equal(l,b))return r;
      if(equal(r,b)||equal(l,r))return l;
      if(key==='ev'&&[b,l,r].some(v=>v?.entity?.startsWith('passwordVault'))){conflict=true;return l;}
      if(l&&r&&typeof l==='object'&&typeof r==='object'&&!Array.isArray(l)&&!Array.isArray(r)){
        const out=Object.create(null);for(const k of new Set([...Object.keys(b||{}),...Object.keys(l),...Object.keys(r)])){const v=merge(b?.[k],l[k],r[k],k);if(v!==undefined)out[k]=v;}return out;
      }
      if(Array.isArray(l)&&Array.isArray(r)&&['checkpoints','costs'].includes(key)){
        const bm=new Map((b||[]).map(x=>[x.id,x])),lm=new Map(l.map(x=>[x.id,x])),rm=new Map(r.map(x=>[x.id,x]));
        const order=[...new Set([...l.map(x=>x.id),...r.map(x=>x.id),...(b||[]).map(x=>x.id)])];
        return order.map(id=>merge(bm.get(id),lm.get(id),rm.get(id),id)).filter(x=>x!==undefined);
      }
      if(Array.isArray(l)&&Array.isArray(r)&&key==='photoIDs'){
        const bs=new Set(b||[]),ls=new Set(l),rs=new Set(r);return [...new Set([...l,...r])].filter(x=>!bs.has(x)||(ls.has(x)&&rs.has(x)));
      }
      conflict=true;return l;
    }
    return {value:merge(base,local,remote,'record')??null,conflict};
  }
  return {canonical,equal,mergeRecord};
});
"""#
}
