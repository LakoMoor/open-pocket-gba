import AppKit
import Darwin

// The wire protocol is shared with the web client. Publish complete, ordered frames.
final class Frames {
    var buffer = [UInt8](), pixels = [UInt8](repeating: 0, count: 240*160*4)
    var next = 0
    func feed(_ bytes: [UInt8], onFrame: ([UInt8]) -> Void) {
        buffer += bytes
        var pos = 0
        while buffer.count-pos >= 5 {
            guard buffer[pos..<pos+4].elementsEqual([71,66,65,49]) else { pos += 1; continue }
            let row = Int(buffer[pos+4])
            guard row < 160 else { pos += 1; continue }
            var i = pos+5, width = 0
            while width < 240 && i+3 <= buffer.count {
                let n = Int(buffer[i])
                if n==0 || width+n>240 { width=241; break }
                width+=n; i+=3
            }
            if width>240 { pos+=1; next=160; continue }
            if width<240 { break }
            if row==0 { next=0 }
            if row==next {
                var out=row*240*4
                for j in stride(from:pos+5,to:i,by:3) {
                    let p=Int(buffer[j+1]) | Int(buffer[j+2])<<8
                    let rgb=[0,5,10].map { (shift:Int) -> UInt8 in
                        let v=p>>shift & 31
                        return UInt8(v<<3 | v>>2)
                    }
                    for _ in 0..<buffer[j] {
                        pixels[out]=rgb[0]; pixels[out+1]=rgb[1]; pixels[out+2]=rgb[2]; pixels[out+3]=255; out+=4
                    }
                }
                next+=1
                if next==160 { onFrame(pixels) }
            } else { next=160 }
            pos=i
        }
        buffer.removeFirst(pos)
    }
}
final class Studio: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let win=NSWindow(contentRect:NSMakeRect(0,0,660,540),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    let ports=NSPopUpButton(), connect=NSButton(), save=NSButton()
    let state=NSTextField(labelWithString:"Подключите Tang Nano 20K через USB-C.")
    let screen=NSImageView()
    var fd:Int32 = -1, old=termios(), source:DispatchSourceRead?, timer:Timer?, frames=Frames()
    var last:CGImage?, total=0, held=Set<String>()
    let keys:[UInt16:String]=[126:"U",125:"D",123:"L",124:"R",7:"A",6:"B",12:"Q",14:"E",36:"T",46:"M",120:"X"]
    func applicationDidFinishLaunching(_ note:Notification) {
        NSApp.setActivationPolicy(.regular)
        win.title="Open Pocket GBA Studio"; win.delegate=self;win.minSize=NSMakeSize(520,440)
        win.appearance=NSAppearance(named:.darkAqua)
        win.titlebarAppearsTransparent=true
        win.backgroundColor=NSColor(srgbRed:0.11,green:0.10,blue:0.16,alpha:1)
        let root=NSStackView();root.orientation = .vertical;root.spacing=12
        root.edgeInsets=NSEdgeInsets(top:16,left:16,bottom:16,right:16)
        let heading=NSTextField(labelWithString:"Open Pocket GBA")
        heading.font = .systemFont(ofSize:26,weight:.bold)
        heading.textColor = NSColor(srgbRed:0.85,green:0.77,blue:1,alpha:1)
        root.addArrangedSubview(heading)
        let refresh=NSButton(title:"Обновить",target:self,action:#selector(scan))
        connect.title="Подключить";connect.target=self;connect.action=#selector(toggle)
        save.title="Сохранить PNG";save.target=self;save.action=#selector(png);save.isEnabled=false
        connect.bezelColor=NSColor(srgbRed:0.26,green:0.54,blue:0.42,alpha:1)
        state.font = .monospacedSystemFont(ofSize:12,weight:.regular)
        let bar=NSStackView(views:[ports,refresh,connect,save]);root.addArrangedSubview(bar)
        screen.imageScaling = .scaleProportionallyUpOrDown;screen.wantsLayer=true;screen.layer?.backgroundColor=NSColor.black.cgColor
        screen.layer?.cornerRadius=10;screen.layer?.masksToBounds=true
        root.addArrangedSubview(screen);root.addArrangedSubview(state)
        root.addArrangedSubview(NSTextField(labelWithString:"Стрелки · X/Z — A/B · Q/E — L/R · Enter/Shift — Start/Select · M — меню · F2 — сброс"))
        win.contentView=root;screen.widthAnchor.constraint(equalTo:root.widthAnchor,constant:-32).isActive=true
        scan();win.center();win.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp,.flagsChanged]) { [weak self] event in
            guard let s=self,s.fd>=0,s.win.isKeyWindow,!event.modifierFlags.contains(.command) else{return event}
            if event.type == .flagsChanged {
                if [56,60].contains(event.keyCode){s.key("S",event.modifierFlags.contains(.shift));return nil}
            } else if let k=s.keys[event.keyCode] {s.key(k,event.type == .keyDown);return nil}
            return event
        }
    }
    @objc func scan() {
        let names=((try? FileManager.default.contentsOfDirectory(atPath:"/dev")) ?? []).filter{$0.hasPrefix("cu.usb") || $0.hasPrefix("cu.wch")}.sorted()
        let previous=ports.titleOfSelectedItem
        ports.removeAllItems();ports.addItems(withTitles:names)
        if let n=previous,names.contains(n){ports.selectItem(withTitle:n)} else if let n=names.last {ports.selectItem(withTitle:n)}
    }
    func send(_ text:String) {guard fd>=0 else{return};let bytes=Array(text.utf8);_ = bytes.withUnsafeBytes {Darwin.write(fd,$0.baseAddress,bytes.count)}}
    func key(_ k:String,_ down:Bool){if down {if held.insert(k).inserted{send(k)}}else if held.remove(k) != nil {send(k.lowercased())}}
    func windowDidResignKey(_ n:Notification){held.removeAll();send("0")}
    func stop(_ message:String){
        timer?.invalidate();timer=nil;source?.cancel();source=nil
        if fd>=0 {send("0");tcsetattr(fd,TCSANOW,&old);Darwin.close(fd);fd = -1}
        held.removeAll();ports.isEnabled=true;connect.title="Подключить";state.stringValue=message
    }
    @objc func toggle(){
        if fd>=0 {stop("USB отключён");return}
        guard let port=ports.titleOfSelectedItem else {scan();return}
        fd=Darwin.open("/dev/"+port,O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd>=0 else {state.stringValue=String(cString:strerror(errno));return}
        guard tcgetattr(fd,&old)==0 else {stop("Ошибка доступа к UART");return}
        var config=old;cfmakeraw(&config);cfsetspeed(&config,speed_t(B115200))
        guard tcsetattr(fd,TCSANOW,&config)==0 else {stop("Не удалось настроить UART");return}
        tcflush(fd,TCIFLUSH);frames=Frames();total=0;last=nil;save.isEnabled=false
        ports.isEnabled=false;connect.title="Отключить";state.stringValue="Ожидание кадра FPGA…"
        let stream=DispatchSource.makeReadSource(fileDescriptor:fd,queue:.main);source=stream
        stream.setEventHandler { [weak self] in self?.receive() };stream.resume()
        send("0~V");timer=Timer.scheduledTimer(withTimeInterval:1.5,repeats:true){[weak self] _ in self?.send("~V")}
    }
    func receive(){
        var buf=[UInt8](repeating:0,count:8192)
        let n=Darwin.read(fd,&buf,buf.count)
        if n<=0 {if n==0 || (errno != EAGAIN && errno != EINTR){stop("USB отключён")};return}
        frames.feed(Array(buf.prefix(n))) { bytes in
            let provider=CGDataProvider(data:Data(bytes) as CFData)!
            guard let img=CGImage(width:240,height:160,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:960,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent) else{return}
            self.last=img;self.screen.image=NSImage(cgImage:img,size:NSMakeSize(480,320));self.total+=1;self.save.isEnabled=true
            self.state.stringValue="USB · 115200 бод · кадров: "+String(self.total);self.send("V")
        }
    }
    @objc func png(){guard let image=last else{return};let panel=NSSavePanel();panel.nameFieldStringValue="open-pocket-gba.png"
        if panel.runModal() == .OK,let url=panel.url {do{try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])?.write(to:url)}catch{state.stringValue=error.localizedDescription}}
    }
    func applicationWillTerminate(_ n:Notification){stop("USB отключён")}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
// Automation entry point shares the desktop application's frame decoder.
if CommandLine.arguments.count==4 && CommandLine.arguments[1]=="--capture" {
    let path=CommandLine.arguments[2]
    let fd=Darwin.open(path,O_RDWR | O_NOCTTY | O_NONBLOCK)
    guard fd>=0 else{perror(path);exit(1)}
    var old=termios()
    guard tcgetattr(fd,&old)==0 else{perror("tcgetattr");exit(1)}
    var cfg=old;cfmakeraw(&cfg);cfsetspeed(&cfg,speed_t(B115200))
    guard tcsetattr(fd,TCSANOW,&cfg)==0 else{perror("tcsetattr");exit(1)}
    tcflush(fd,TCIFLUSH)
    var request=UInt8(86)
    _=Darwin.write(fd,&request,1)
    let decoder=Frames(), end=Date().addingTimeInterval(30)
    var complete=false
    while !complete && Date()<end {
        var buf=[UInt8](repeating:0,count:8192)
        let n=Darwin.read(fd,&buf,buf.count)
        if n>0 {decoder.feed(Array(buf.prefix(n))) { bytes in
            let provider=CGDataProvider(data:Data(bytes) as CFData)!
            let img=CGImage(width:240,height:160,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:960,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
            do {guard let png=NSBitmapImageRep(cgImage:img).representation(using:.png,properties:[:]) else{return}
                try png.write(to:URL(fileURLWithPath:CommandLine.arguments[3]));complete=true
            } catch {fputs("PNG write failed\n",stderr)}
        }} else if n<0 && errno != EAGAIN && errno != EINTR {break}
        else {usleep(3000)}
    }
    tcsetattr(fd,TCSANOW,&old);Darwin.close(fd)
    exit(complete ? 0 : 1)
}
let app=NSApplication.shared
let studio=Studio()
app.delegate=studio
app.run()
