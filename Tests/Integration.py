"""Exercise only a temporary Unix-domain server, synthetic profiles and private DB."""
import http.server,socketserver,threading,tempfile,time,pathlib,os,json,subprocess,sqlite3,signal
from contextlib import closing
root=pathlib.Path(__file__).resolve().parents[1]
b=root/'build/流量簿.app/Contents/MacOS'
total=600
fail=False
class API(http.server.BaseHTTPRequestHandler):
 protocol_version='HTTP/1.1'
 def do_GET(self):
  obj={'version':'test'} if self.path=='/version' else {'uploadTotal':total,'downloadTotal':0,'connections':[{'id':'x','upload':total,'download':0,'chains':['Test A']}]}
  if fail and self.path!='/version':obj={'newAPI':True}
  data=json.dumps(obj).encode()
  self.send_response(200);self.send_header('Content-Length',str(len(data)));self.end_headers();self.wfile.write(data)
 def log_message(self,*args):pass
class Server(socketserver.ThreadingMixIn,socketserver.UnixStreamServer):
 daemon_threads=True
def wait(fn,limit=9):
 s=time.monotonic()
 while time.monotonic()-s<limit:
  try:
   if fn():return
  except (sqlite3.Error,IndexError):pass
  time.sleep(.08)
 raise TimeoutError()
def count():
 with closing(sqlite3.connect(str(d/'FlowScope.sqlite'))) as db:
  return db.execute("select coalesce(sum(up),0) from usage where uid='@total'").fetchone()[0]
def meta(key):
 with closing(sqlite3.connect(str(d/'FlowScope.sqlite'))) as db:
  return db.execute("select value from meta where key=?",(key,)).fetchall()[0][0]
with tempfile.TemporaryDirectory(dir='/tmp') as td:
 d=pathlib.Path(td)
 (d/'profiles').mkdir()
 (d/'profiles.yaml').write_text('current: a\nitems:\n- {uid: a, type: remote, name: Local, file: a.yaml}\n')
 for f in [d/'profiles/a.yaml',d/'clash-verge.yaml']:
  f.write_text("proxies:\n- {name: Test A, server: lab, port: 12345, type: http}\n")
 path=str(d/'lab.sock')
 server=Server(path,API)
 threading.Thread(target=server.serve_forever,daemon=True).start()
 def start():return subprocess.Popen([b/'FlowWatch',b/'FlowReader','--test',d,d,path])
 p=start()
 try:
  wait(lambda:meta('status')=='ok')
  assert count()==0
  print("PASS baseline",flush=True)
  lock=start()
  assert lock.wait(4)==0
  print("PASS single instance",flush=True)
  total=1200
  wait(lambda:count()==600)
  total=1500
  time.sleep(.6)
  child=int(subprocess.check_output(['pgrep','-P',str(p.pid)]))
  os.kill(child,signal.SIGKILL)
  assert p.wait(5)!=0
  p=start()
  wait(lambda:count()==900)
  print("PASS SIGKILL recovery, no duplicates",flush=True)
  child=int(subprocess.check_output(['pgrep','-P',str(p.pid)]))
  t=time.monotonic()
  os.kill(child,signal.SIGSTOP)
  assert p.wait(17)!=0
  print("PASS hang detected",round(time.monotonic()-t,2),flush=True)
  p=start();total=1640
  wait(lambda:count()==1040)
  fail=True;wait(lambda:meta('status')=='error',16)
  fail=False;total=1660
  wait(lambda:count()==1060)
  print("PASS invalid response / recovery",flush=True)
  p.terminate();p.wait(6)
  server.shutdown();server.server_close()
  p=start();assert p.wait(6)==0
  print("PASS stale socket exits",flush=True)
 finally:
  if p.poll() is None:p.terminate();p.wait(6)
