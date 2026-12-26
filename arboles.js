// Árboles GLB instanciados: 2 niveles de detalle, celdas y colisión de tronco.
import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";

const TIPOS=["arbol","palmera","pino","sauce","abanico"];
const CELDA=80, CERCA=60, LEJOS=300, G=8;
const lista=[], grilla=new Map(), celdas=[];

const viento={value:0};
let sol=null,dirSol=new THREE.Vector3(), puesta=new THREE.Vector3();

// Viento en la GPU: el tronco casi no se mueve abajo y las hojas tiemblan.
function mover(mat,copa){
  mat.onBeforeCompile=(s)=>{
    s.uniforms.uViento=viento;
    s.vertexShader="uniform float uViento;\n"+s.vertexShader.replace("#include <begin_vertex>",`#include <begin_vertex>
      float fz=position.y*position.y, fase=instanceMatrix[3].x*.31+instanceMatrix[3].z*.17;
      transformed.x+=(sin(uViento*1.3+fase)+.4*sin(uViento*2.9+fase*2.))*.018*fz;
      transformed.z+=cos(uViento*1.1+fase)*.012*fz;
      ${copa?"transformed.xyz+=sin(uViento*4.+position.x*23.+position.z*19.+position.y*17.)*.005;":""}`);
    // hojas: misma luz de los dos lados, así no quedan negras de atrás
    if(copa)s.fragmentShader=s.fragmentShader.replace("#include <normal_fragment_begin>","#include <normal_fragment_begin>\n normal=normalize(vNormal);");
  };
  mat.customProgramCacheKey=()=>"arbol"+(copa?1:0);
  return mat;
}
function material(geo,orig){
  const copa=geo.boundingBox.min.y>.15;
  geo.computeVertexNormals();
  if(copa){ // normales redondeadas: un lado de la copa al sol y el otro en sombra
    const p=geo.attributes.position,n=geo.attributes.normal,v=new THREE.Vector3();
    for(let i=0;i<p.count;i++){v.set(p.getX(i),(p.getY(i)-.62)*1.3+.08,p.getZ(i)).normalize();n.setXYZ(i,v.x,v.y,v.z);}
  }
  const base={map:orig.map,alphaTest:orig.alphaTest||(orig.transparent?.5:0),side:THREE.DoubleSide};
  const mat=mover(new THREE.MeshLambertMaterial({...base,color:orig.color,vertexColors:orig.vertexColors}),copa);
  if(copa){mat.emissive=new THREE.Color(0x0c1405);}
  const sombra=mover(new THREE.MeshDepthMaterial({...base,depthPacking:THREE.RGBADepthPacking}),false);
  return {mat,sombra};
}
function luces(renderer,scene,luz){
  sol=luz; renderer.shadowMap.enabled=true; renderer.shadowMap.type=THREE.PCFSoftShadowMap;
  sol.castShadow=true; sol.shadow.mapSize.set(1024,1024); sol.shadow.bias=-.0008; sol.shadow.normalBias=.05;
  Object.assign(sol.shadow.camera,{left:-45,right:45,top:45,bottom:-45,near:1,far:260});
  sol.shadow.camera.updateProjectionMatrix(); scene.add(sol.target);
  scene.traverse((o)=>{if(o.isMesh&&(o.material.isMeshStandardMaterial||o.material.isMeshLambertMaterial))o.receiveShadow=true;});
}
function agregar(tipo,x,y,z,alto){
  const a={tipo,x,y,z,alto,giro:((Math.sin(x*12.9898+z*78.233)*43758.5453)%1)*6.283,
    r:Math.max(.25,Math.min(.6,alto*(tipo==="palmera"||tipo==="abanico"?.03:.045)))};
  lista.push(a);
  const k=Math.floor(x/G)+","+Math.floor(z/G);
  (grilla.get(k)||grilla.set(k,[]).get(k)).push(a);
}
function choca(x,z,r,prueba){
  const i=Math.floor(x/G),j=Math.floor(z/G);
  for(let a=i-1;a<=i+1;a++)for(let b=j-1;b<=j+1;b++)for(const t of grilla.get(a+","+b)||[])
    if(Math.hypot(x-t.x,z-t.z)<t.r+r&&prueba(t.y-.3,t.y+t.alto*.6))return true;
  return false;
}
// Cada GLB trae tronco, copa y un disco de sombra plano: se usan tronco y copa.
async function cargar(url){
  const g=await new GLTFLoader().loadAsync(url); g.scene.updateMatrixWorld(true);
  const partes=[];
  g.scene.traverse((o)=>{
    if(!o.isMesh)return;
    const geo=o.geometry.clone().applyMatrix4(o.matrixWorld); geo.computeBoundingBox();
    if(geo.boundingBox.max.y-geo.boundingBox.min.y<.1)return;
    partes.push({geo,orig:o.material});
  });
  const b=new THREE.Box3(); partes.forEach((p)=>b.union(p.geo.boundingBox));
  const h=b.max.y-b.min.y,tope=b.min.y+h*.08; let cx=0,cz=0,n=0;
  for(const {geo} of partes){const p=geo.attributes.position;for(let i=0;i<p.count;i++)if(p.getY(i)<tope){cx+=p.getX(i);cz+=p.getZ(i);n++;}}
  for(const {geo} of partes){geo.translate(-cx/n,-b.min.y,-cz/n);geo.scale(1/h,1/h,1/h);}
  return partes.map((p)=>{p.geo.computeBoundingBox();return {geo:p.geo,...material(p.geo,p.orig)};});
}
async function construir(scene,renderer,luz){
  luces(renderer,scene,luz);
  const d=new THREE.Object3D();
  await Promise.all(TIPOS.map(async(tipo)=>{
    try{
      const niveles=await Promise.all([cargar(`assets/arboles/${tipo}.glb`),cargar(`assets/arboles/${tipo}_lejos.glb`)]);
      const porCelda=new Map();
      for(const a of lista)if(a.tipo===tipo){const k=Math.floor(a.x/CELDA)+","+Math.floor(a.z/CELDA);(porCelda.get(k)||porCelda.set(k,[]).get(k)).push(a);}
      for(const arr of porCelda.values()){
        const caja=new THREE.Box3();
        for(const a of arr){caja.expandByPoint(new THREE.Vector3(a.x-a.alto,a.y,a.z-a.alto));caja.expandByPoint(new THREE.Vector3(a.x+a.alto,a.y+a.alto,a.z+a.alto));}
        const esfera=caja.getBoundingSphere(new THREE.Sphere());
        const [cerca,lejos]=niveles.map((partes,nivel)=>partes.map(({geo,mat,sombra})=>{
          const g=new THREE.BufferGeometry(); g.setIndex(geo.index);
          for(const k in geo.attributes)g.setAttribute(k,geo.attributes[k]);
          g.boundingSphere=esfera; // r149 descarta las instancias según esta esfera
          const im=new THREE.InstancedMesh(g,mat,arr.length);
          arr.forEach((a,i)=>{d.position.set(a.x,a.y-.1,a.z);d.rotation.y=a.giro;d.scale.setScalar(a.alto);d.updateMatrix();im.setMatrixAt(i,d.matrix);});
          im.castShadow=im.receiveShadow=true; im.customDepthMaterial=sombra; im.visible=false; scene.add(im); return im;
        }));
        celdas.push({cerca,lejos,c:esfera.center,r:esfera.radius});
      }
    }catch(e){console.warn("No se pudo cargar "+tipo,e);}
  }));
}
function actualizar(p){
  viento.value=performance.now()/1000;
  if(sol){ // la zona con sombras sigue a la cámara
    if(!sol.position.equals(puesta))dirSol.copy(sol.position).normalize(); // el juego mueve el sol
    sol.target.position.set(p.x,0,p.z); sol.position.copy(dirSol).multiplyScalar(120).add(sol.target.position); puesta.copy(sol.position);
  }
  for(const c of celdas){
    const d=Math.hypot(p.x-c.c.x,p.z-c.c.z)-c.r*.7;
    for(const m of c.cerca)m.visible=d<CERCA;
    for(const m of c.lejos)m.visible=d>=CERCA&&d<LEJOS;
  }
}
export const Arboles={agregar,choca,construir,actualizar,lista};
