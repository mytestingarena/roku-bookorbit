const http = require('http');
let tokenGen = 0;
const log = [];
const srv = http.createServer((req, res) => {
  let body = '';
  req.on('data', c => body += c);
  req.on('end', () => {
    log.push(`${req.method} ${req.url} auth=${req.headers.authorization || '-'} body=${body}`);
    const send = (code, obj) => { res.writeHead(code, {'content-type':'application/json'}); res.end(obj === undefined ? '' : JSON.stringify(obj)); };
    if (req.url === '/api/v1/auth/login') {
      const b = JSON.parse(body);
      if (b.password !== 'pw') return send(401, {message:'Invalid credentials'});
      tokenGen++;
      return send(200, {accessToken:'acc'+tokenGen, accessTokenExpiresAt:new Date(Date.now()+900000).toISOString(), refreshToken:'ref'+tokenGen, refreshTokenExpiresAt:'2027-01-01T00:00:00.000Z', sessionId:1, user:{id:1,username:'rudy',name:'Rudy'}});
    }
    if (req.url === '/api/v1/auth/refresh') {
      const b = JSON.parse(body);
      if (!b.refreshToken || !b.refreshToken.startsWith('ref')) return send(401, {});
      tokenGen++;
      return send(200, {accessToken:'acc'+tokenGen, accessTokenExpiresAt:new Date(Date.now()+900000).toISOString(), refreshToken:'ref'+tokenGen, refreshTokenExpiresAt:'2027-01-01T00:00:00.000Z', sessionId:1});
    }
    const auth = req.headers.authorization || '';
    if (req.url === '/api/v1/expire') { // pretends token is stale unless it's the newest
      if (auth !== 'Bearer acc'+tokenGen) return send(401, {});
      return send(200, {ok:true});
    }
    if (!auth.startsWith('Bearer ')) return send(401, {});
    if (req.url === '/api/v1/books/query') return send(200, {items:[{id:7,title:null,authors:["Ann"],narrators:["Bob"],files:[{id:70,format:"m4b",role:"audio",sizeBytes:1}],hasCover:true,readingProgress:null,seriesName:null,seriesIndex:null}],total:1,page:0,size:60});
    if (req.url.startsWith('/api/v1/books/7/audio-progress') && req.method==='PATCH') { res.writeHead(204); return res.end(); }
    return send(404, {});
  });
});
srv.listen(18080, () => console.log('listening'));
process.on('SIGTERM', () => { console.log(log.join('\n')); process.exit(0); });
