// All commands operate on these two in-memory guests. No shell or network calls.
(() => {
  const find = id => document.getElementById(id);
  const output = find('output');
  const input = find('command');
  const history = [];
  let cursor = 0;
  const guests = Array.from(document.querySelectorAll('[data-vm]'), (button, index) => {
    const name = button.dataset.vm;
    const subnet = '192.168.'+(64+index);
    return {name, button, paused:false, ip:subnet+'.10', subnet:subnet+'.0/24',
      lane:find('lane-'+name), targets:[...document.querySelectorAll('[data-route="'+name+'"]')]};
  });
  guests.sort((a,b)=>a.name.localeCompare(b.name));
  const shell = output.parentElement;
  const motion = find('motion');
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  let enabled = true;
  let frame;
  let surprise;
  function stopPacket(){
    cancelAnimationFrame(frame);
    guests.forEach(g=>g.lane.querySelector('.packet').style.opacity='0');
  }
  function applyMotion(){
    const active = enabled && !reduced.matches;
    document.documentElement.classList.toggle('motion',active);
    motion.textContent = active?'Motion on':'Motion off';
    motion.setAttribute('aria-pressed',active);
    motion.disabled = reduced.matches;
    motion.title = reduced.matches?'Motion disabled by system settings':'Toggle animation';
    if(!active) {
      stopPacket();
    }
  }
  motion.onclick = () => {enabled = !enabled;applyMotion()};
  reduced.addEventListener('change',applyMotion);
  applyMotion();

  function travel(g) {
    if(!document.documentElement.classList.contains('motion')) return;
    const path = g.lane.querySelector('.route');
    const packet = g.lane.querySelector('.packet');
    const length = path.getTotalLength();
    const start = performance.now();
    function move(now){
      const progress = Math.max(0,(now-start)/1300);
      if(progress>=1) {packet.style.opacity='0';return}
      const p = path.getPointAtLength((1-Math.abs(1-progress*2))*length);
      packet.setAttribute('transform','translate('+p.x+' '+p.y+')');
      packet.style.opacity='1';
      frame=requestAnimationFrame(move);
    }
    frame=requestAnimationFrame(move);
  }
  function map(g,command,result,animate=false) {
    stopPacket();
    for(const guest of guests) {
      [guest.lane,...guest.targets].forEach(el=>el.classList.toggle('current',guest===g));
    }
    const reply=find('reply');
    const prompt=document.createElement('i');
    prompt.textContent='❯ ';
    reply.replaceChildren(prompt,command+'\n'+result);
    if(animate) travel(g);
  }
  function setPaused(g,paused){
    g.paused=paused;
    const action=(paused?'Resume ':'Pause ')+g.name;
    [g.button,g.lane,...g.targets].forEach(el=>el.classList.toggle('is-paused',paused));
    g.button.title=action;
    g.button.setAttribute('aria-label',action);
    g.button.querySelector('.glyph').innerHTML=glyph(paused?'running':'paused');
    const label=(paused?'Resume ':'Ask ')+g.name;
    g.targets[0].lastElementChild.textContent=label;
    g.targets[0].firstElementChild.innerHTML=glyph(paused?'running':'terminal');
    g.targets[1].setAttribute('aria-label',label+' at '+g.ip);
    g.targets[1].querySelector('strong').textContent=g.name+(paused?' Ⅱ':'');
  }

  // Only explicit DOM nodes add formatting. All strings remain literal text.
  function formatted(tag,text,className=''){
    const node=document.createElement(tag);
    if(className) node.className=className;
    node.textContent=text;
    return node;
  }
  function print(command, lines=[]){
    const entry=document.createElement('pre');
    entry.append(formatted('i','❯ '),command);
    for(const line of lines) entry.append('\n',...(Array.isArray(line)?line:[line]));
    output.append(entry);
    if(output.childElementCount>40) output.firstElementChild.remove();
    shell.scrollTop=shell.scrollHeight;
  }
  function list(command='spook ps'){
    const rows=guests.map(g=>{
      const state=g.paused?formatted('mark','paused'):formatted('i','running');
      return [g.name.padEnd(7)+'macos  ',state,g.paused?'   4':'  4',
        formatted('b','     8G','extra'),formatted('b','      '+g.ip,'wide')];
    });
    const header=formatted('span','NAME   OS     STATE    CPUS');
    header.append(formatted('b','  MEMORY','extra'),formatted('b','  RESERVED IP','wide'));
    print(command,[header,...rows]);
  }
  function pause(g,paused){
    const verb=paused?'pause':'resume';
    const command='spook '+verb+' '+g.name;
    const result=(paused?'Paused ':'Resumed ')+g.name+'.';
    setPaused(g,paused);
    print(command,[result]);
    map(g,command,result);
  }
  const resumeHint = g=>'Run spook resume '+g.name+' first.';
  const query = g=>'spook exec '+g.name+' -- hostname';
  function ask(g){
    if(g.paused){pause(g,false);return}
    const answer=g.name+'.local';
    map(g,query(g),answer,true);
    print(query(g),[answer]);
  }
  function network(){
    const rows=guests.map(g=>[g.name.padEnd(7),formatted('b','shared  '+g.subnet+'  ','wide'),g.ip]);
    const header=formatted('span','NAME   ');
    header.append(formatted('b','MODE    SUBNET           ','wide'),'RESERVED IP');
    print('spook network list',[header,...rows]);
  }
  for(const g of guests){
    g.button.onclick=()=>pause(g,!g.paused);
    g.targets.forEach(el=>el.onclick=()=>ask(g));
  }
  function reset(){
    clearTimeout(surprise);
    find('demo').classList.remove('boo');
    guests.forEach(g=>setPaused(g,false));
    history.length=cursor=0;
    output.replaceChildren();
    input.value='';
    list();
    const dev=guests.find(g=>g.name==='dev');
    map(dev,query(dev),'dev.local');
  }
  function boo(){
    const panel=find('demo');
    clearTimeout(surprise);
    panel.classList.add('boo');
    print('boo',[formatted('i','✦  Double agents!  ✦'),'Both guests are undercover.','Their VM states are unchanged.']);
    surprise=setTimeout(()=>panel.classList.remove('boo'),5000);
  }
  function help(command='help'){
    print(command,[[formatted('i','Demo commands'),' · use dev or build'],'spook ps      spook ip dev',
      'spook pause dev','spook resume dev','spook exec dev -- hostname','spook network list',formatted('span','↑ ↓ history · clear · reset · boo')]);
  }
  function run(command){
    if(command==='help'||command==='spook --help'||command==='spook') return help(command);
    if(command==='reset') return reset();
    if(command==='boo') return boo();
    if(command==='clear') return output.replaceChildren();
    if(command==='spook ps'||command==='spook ps -a'||command==='spook ps --all') return list(command);
    if(command==='spook network list') return network();
    for(const g of guests){
      if(command===query(g)){
        if(g.paused) return print(command,[resumeHint(g)]);
        return ask(g);
      }
      if(command==='spook ip '+g.name) return print(command,[g.ip]);
      if(command==='spook pause '+g.name||command==='spook resume '+g.name){
        const paused=command.startsWith('spook pause ');
        if(paused===g.paused) return print(command,[g.name+' is already '+(paused?'paused.':'running.')]);
        return pause(g,paused);
      }
    }
    print(command,[[formatted('mark','Unknown demo command.'),' Type help for examples.']]);
  }
  find('help').onclick=()=>{help();input.focus()};
  shell.onclick=event=>{
    if(event.target!==input && window.getSelection().isCollapsed) input.focus();
  };
  find('prompt').onsubmit=event=>{
    event.preventDefault();
    const command=input.value.trim().replace(/\s+/g,' ');
    input.value='';
    if(command){
      if(history.length>=40) history.shift();
      history.push(command);
      cursor=history.length;
      run(command);
    }else print('');
  };
  input.onkeydown=event=>{
    if(event.ctrlKey && event.key==='l'){
      event.preventDefault();
      output.replaceChildren();
      return;
    }
    if(event.key==='Escape'){input.value='';cursor=history.length}
    if(event.key!=='ArrowUp'&&event.key!=='ArrowDown')return;
    event.preventDefault();
    cursor=Math.max(0,Math.min(history.length,cursor+(event.key==='ArrowUp'?-1:1)));
    input.value=history[cursor]||'';
  };
  reset();
})();

if (window.AsciinemaPlayer) {
  AsciinemaPlayer.create('assets/top.cast', document.getElementById('top-player'), {
    autoPlay: false, preload: true, fit: 'width', poster: 'npt:2'
  });
}
