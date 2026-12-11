// Deploy with verify_jwt=false and replace the placeholder with the SHA-256 of a private teacher code.
const TEACHER_HASH = "__TEACHER_SHA256__";
const origin = "https://aviramdaganp-beep.github.io";
const cors = {"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"apikey, content-type, authorization","Access-Control-Allow-Methods":"POST, OPTIONS","Vary":"Origin","Cache-Control":"no-store"};
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
async function validCode(code:unknown){
 if(typeof code!=="string"||code.length>100||TEACHER_HASH.length!==64)return false;
 const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(code.trim()))),b=>b.toString(16).padStart(2,"0")).join("");
 let diff=0;for(let i=0;i<64;i++)diff|=digest.charCodeAt(i)^TEACHER_HASH.charCodeAt(i);
 return diff===0;
}
Deno.serve(async req=>{
 if(req.headers.get("origin")&&req.headers.get("origin")!==origin)return reply({error:"Forbidden origin"},403);
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 if(req.method!=="POST")return reply({error:"Method not allowed"},405);
 try{
  const raw=await req.text();if(raw.length>4096)return reply({error:"Request too large"},413);
  const {code,id,expectedName,newName}=JSON.parse(raw);
  if(!await validCode(code))return reply({error:"Incorrect teacher code"},403);
  if(typeof id!=="string"||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)||typeof expectedName!=="string"||typeof newName!=="string")return reply({error:"Invalid input"},400);
  const name=newName.normalize("NFKC").trim().replace(/\s+/g," ");
  if(!name||Array.from(name).length>30||/[\u0000-\u001f\u007f]/.test(name))return reply({error:"Invalid name"},400);
  const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if(!url||!key)return reply({error:"Server configuration unavailable"},503);
  const res=await fetch(url+"/rest/v1/rpc/noterush_teacher_rename",{method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({p_player_id:id,p_expected_name:expectedName,p_new_name:name})});
  const data=await res.json();
  if(!res.ok){
   if(data.code==="23505")return reply({error:"Name already in use"},409);
   if(data.code==="40001")return reply({error:"Player name changed; refresh first"},409);
   if(data.code==="P0002")return reply({error:"Player not found"},404);
   if(data.code==="22023")return reply({error:"Invalid name"},400);
   return reply({error:"Database request failed"},502);
  }
  return reply({player:data});
 }catch(_){return reply({error:"Rename request failed"},500)}
});
