const json=(data,status=200,headers={})=>new Response(JSON.stringify(data),{status,headers:{"content-type":"application/json; charset=utf-8","cache-control":"no-store",...headers}});
const cors=(origin)=>({"access-control-allow-origin":origin,"access-control-allow-credentials":"true","access-control-allow-methods":"GET,POST,PATCH,DELETE,OPTIONS","access-control-allow-headers":"content-type","vary":"Origin"});
const enc=s=>new TextEncoder().encode(s);
const hex=b=>[...new Uint8Array(b)].map(x=>x.toString(16).padStart(2,"0")).join("");
const hash=async s=>hex(await crypto.subtle.digest("SHA-256",enc(s)));
const b64u=b=>btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/,"");
const token=()=>b64u(crypto.getRandomValues(new Uint8Array(32)));
const cookie=(v,maxAge)=>`gview_session=${v}; Path=/; HttpOnly; Secure; SameSite=None; Max-Age=${maxAge}`;
const allowedTables={series:["title","slug","synopsis","genre","poster_url","banner_url","age_rating","release_year","status","featured"],seasons:["series_id","season_number","title","synopsis","status"],episodes:["season_id","episode_number","title","synopsis","thumbnail_url","duration_seconds","is_free","status","release_at"],membership_plans:["name","amount_paise","duration_days","active","display_order"]};
function parseCookie(h){return (h||"").split(";").map(x=>x.trim()).find(x=>x.startsWith("gview_session="))?.slice(14)||""}
async function adminSession(req,env){const t=parseCookie(req.headers.get("cookie"));if(!t)return null;const h=await hash(t);return await env.DB.prepare("SELECT s.id,s.admin_id,a.username,a.display_name,a.role FROM sessions s JOIN admin_users a ON a.id=s.admin_id WHERE s.token_hash=? AND s.expires_at>CURRENT_TIMESTAMP AND a.active=1").bind(h).first()}
async function userSession(req,env){const t=parseCookie(req.headers.get("cookie"));if(!t)return null;return await env.DB.prepare("SELECT s.id,s.user_id,u.email,u.display_name FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token_hash=? AND s.expires_at>CURRENT_TIMESTAMP").bind(await hash(t)).first()}
async function createSession(env,field,id){const t=token(),h=await hash(t),sid=crypto.randomUUID();await env.DB.prepare(`INSERT INTO sessions(id,${field},token_hash,expires_at) VALUES(?,?,?,datetime('now','+12 hours'))`).bind(sid,id,h).run();return t}
const body=async r=>{try{return await r.json()}catch{return {}}};
const slugify=s=>String(s||"").toLowerCase().trim().replace(/[^a-z0-9]+/g,"-").replace(/^-|-$/g,"");
const safeRow=(table,row)=>Object.fromEntries(Object.entries(row||{}).filter(([k])=>allowedTables[table]?.includes(k)));
export default {async fetch(req,env){
 const url=new URL(req.url),origin=req.headers.get("Origin")||"",corsOrigin=["https://gview-git-feat-production-readiness-ajaysalunkhepqc.vercel.app","https://gview-lcyz1ordt-ajaysalunkhepqc.vercel.app","https://gview-git-main-ajaysalunkhepqc.vercel.app"].includes(origin)?origin:"https://gview-git-feat-production-readiness-ajaysalunkhepqc.vercel.app";
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors(corsOrigin)});
 const headers=cors(corsOrigin);
 try{
  if(url.pathname==="/health")return json({ok:true,service:"gview-api",database:"connected"},200,headers);
  if(url.pathname==="/api/admin/login"&&req.method==="POST"){
   const b=await body(req);if(String(b.username||"").trim().toLowerCase()!=="akshay")return json({error:"Invalid credentials"},401,headers);
   const a=await env.DB.prepare("SELECT id FROM admin_users WHERE username='Akshay' AND active=1").first();if(!a)return json({error:"Admin account is not provisioned"},503,headers);
   const supplied=String(b.password||"");const credential=await env.DB.prepare("SELECT salt,password_hash FROM admin_credentials WHERE admin_id=?").bind(a.id).first();if(!credential)return json({error:"Admin credentials are not configured"},503,headers);const saltBytes=Uint8Array.from(atob(credential.salt.replace(/-/g,"+").replace(/_/g,"/")+"=="),c=>c.charCodeAt(0));const key=await crypto.subtle.importKey("raw",enc(supplied),"PBKDF2",false,["deriveBits"]);const bits=await crypto.subtle.deriveBits({name:"PBKDF2",salt:saltBytes,iterations:210000,hash:"SHA-256"},key,256);if(b64u(bits)!==credential.password_hash)return json({error:"Invalid credentials"},401,headers);
   const t=await createSession(env,"admin_id",a.id);return json({ok:true,admin:{username:"Akshay",role:"super_admin"}},200,{...headers,"set-cookie":cookie(t,43200)});
  }
  if(url.pathname==="/api/admin/logout"&&req.method==="POST"){const t=parseCookie(req.headers.get("cookie"));if(t)await env.DB.prepare("DELETE FROM sessions WHERE token_hash=?").bind(await hash(t)).run();return json({ok:true},200,{...headers,"set-cookie":cookie("",0)})}
  if(url.pathname==="/api/admin/me"&&req.method==="GET"){const a=await adminSession(req,env);return a?json({ok:true,admin:{username:a.username,name:a.display_name,role:a.role}},200,headers):json({error:"Unauthorized"},401,headers)}
  if(url.pathname==="/api/auth/register"&&req.method==="POST"){
   const b=await body(req),email=String(b.email||"").trim().toLowerCase(),password=String(b.password||"");if(!/^\S+@\S+\.\S+$/.test(email)||password.length<10)return json({error:"Enter a valid email and password of at least 10 characters."},400,headers);
   const salt=token(),key=await crypto.subtle.importKey("raw",enc(password),"PBKDF2",false,["deriveBits"]),bits=await crypto.subtle.deriveBits({name:"PBKDF2",salt:enc(salt),iterations:210000,hash:"SHA-256"},key,256),id=crypto.randomUUID();await env.DB.prepare("INSERT INTO users(id,email,password_hash,display_name) VALUES(?,?,?,?)").bind(id,email,salt+"."+b64u(bits),String(b.name||"").slice(0,100)).run();const t=await createSession(env,"user_id",id);return json({ok:true},201,{...headers,"set-cookie":cookie(t,43200)});
  }
  if(url.pathname==="/api/auth/login"&&req.method==="POST"){
   const b=await body(req),email=String(b.email||"").trim().toLowerCase(),u=await env.DB.prepare("SELECT id,password_hash FROM users WHERE email=?").bind(email).first();if(!u)return json({error:"Invalid email or password"},401,headers);const [salt,stored]=u.password_hash.split("."),key=await crypto.subtle.importKey("raw",enc(String(b.password||"")),"PBKDF2",false,["deriveBits"]),bits=await crypto.subtle.deriveBits({name:"PBKDF2",salt:enc(salt),iterations:210000,hash:"SHA-256"},key,256);if(b64u(bits)!==stored)return json({error:"Invalid email or password"},401,headers);const t=await createSession(env,"user_id",u.id);return json({ok:true},200,{...headers,"set-cookie":cookie(t,43200)});
  }
  if(url.pathname==="/api/auth/logout"&&req.method==="POST"){const t=parseCookie(req.headers.get("cookie"));if(t)await env.DB.prepare("DELETE FROM sessions WHERE token_hash=?").bind(await hash(t)).run();return json({ok:true},200,{...headers,"set-cookie":cookie("",0)})}
  if(url.pathname==="/api/auth/me"&&req.method==="GET"){const u=await userSession(req,env);return u?json({ok:true,user:{id:u.user_id,email:u.email,name:u.display_name}},200,headers):json({user:null},200,headers)}
  if(url.pathname==="/api/series"&&req.method==="GET"){const rows=await env.DB.prepare("SELECT id,slug,title,synopsis,genre,poster_url,banner_url,age_rating,release_year,featured FROM series WHERE status='published' ORDER BY featured DESC,created_at DESC").all();return json({data:rows.results||[]},200,headers)}
  if(url.pathname==="/api/admin/dashboard"&&req.method==="GET"){
   const a=await adminSession(req,env);if(!a)return json({error:"Unauthorized"},401,headers);
   const [users,series,seasons,episodes,subs,events]=await Promise.all(["SELECT COUNT(*) n FROM users","SELECT COUNT(*) n FROM series","SELECT COUNT(*) n FROM seasons","SELECT COUNT(*) n FROM episodes","SELECT COUNT(*) n FROM subscriptions WHERE status='active' AND ends_at>CURRENT_TIMESTAMP","SELECT COUNT(*) n FROM playback_events"].map(q=>env.DB.prepare(q).first()));
   return json({users:users.n,series:series.n,seasons:seasons.n,episodes:episodes.n,active_members:subs.n,playback_events:events.n,revenue_paise:null,watch_seconds:null},200,headers)
  }
  if(url.pathname.startsWith("/api/admin/")){
   const a=await adminSession(req,env);if(!a)return json({error:"Unauthorized"},401,headers);
   const table=url.pathname.split("/")[3];if(!allowedTables[table])return json({error:"Unsupported resource"},404,headers);
   if(table==="membership_plans"&&a.role!=="super_admin")return json({error:"Forbidden"},403,headers);
   const id=url.pathname.split("/")[4];
   if(req.method==="GET"){let q="SELECT * FROM "+table,params=[];if(table==="seasons"&&url.searchParams.get("series_id")){q+=" WHERE series_id=?";params.push(url.searchParams.get("series_id"))}if(table==="episodes"&&url.searchParams.get("season_id")){q+=" WHERE season_id=?";params.push(url.searchParams.get("season_id"))}q+=" ORDER BY "+(table==="series"?"created_at DESC":table==="seasons"?"season_number":table==="episodes"?"episode_number":"display_order");const r=await env.DB.prepare(q).bind(...params).all();return json({data:r.results||[]},200,headers)}
   if(req.method==="POST"){const b=await body(req),row=safeRow(table,b);if(table==="series"&&!row.slug)row.slug=slugify(row.title);const keys=Object.keys(row);if(!keys.length)return json({error:"No valid fields"},400,headers);const newId=crypto.randomUUID();const cols=["id",...keys],vals=[newId,...keys.map(k=>row[k])];await env.DB.prepare("INSERT INTO "+table+" ("+cols.join(",")+") VALUES ("+cols.map(()=>"?").join(",")+")").bind(...vals).run();await env.DB.prepare("INSERT INTO admin_audit_logs(actor_admin_id,action,entity_type,entity_id) VALUES(?,?,?,?)").bind(a.admin_id,"create",table,newId).run();return json({data:{id:newId,...row}},201,headers)}
   if(req.method==="PATCH"&&id){const b=await body(req),row=safeRow(table,b),keys=Object.keys(row);if(!keys.length)return json({error:"No valid fields"},400,headers);await env.DB.prepare("UPDATE "+table+" SET "+keys.map(k=>k+"=?").join(",")+(table==="series"?",updated_at=CURRENT_TIMESTAMP":"")+" WHERE id=?").bind(...keys.map(k=>row[k]),id).run();await env.DB.prepare("INSERT INTO admin_audit_logs(actor_admin_id,action,entity_type,entity_id) VALUES(?,?,?,?)").bind(a.admin_id,"update",table,id).run();return json({ok:true},200,headers)}
   if(req.method==="DELETE"&&id){await env.DB.prepare("DELETE FROM "+table+" WHERE id=?").bind(id).run();await env.DB.prepare("INSERT INTO admin_audit_logs(actor_admin_id,action,entity_type,entity_id) VALUES(?,?,?,?)").bind(a.admin_id,"delete",table,id).run();return json({ok:true},200,headers)}
  }
  return json({error:"Not found"},404,headers)
 }catch(e){return json({error:"Request failed",detail:env.ENVIRONMENT==="development"?String(e):undefined},500,headers)}
}};
