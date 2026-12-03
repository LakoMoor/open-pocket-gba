import AppKit
import Darwin
import UniformTypeIdentifiers

// The wire protocol is shared with the web client. Publish complete, ordered frames.
final class Frames {
    var buffer = [UInt8](), pixels = [UInt8](repeating: 0, count: 240*160*4)
    var next = 0, rows = Set<Int>()
    var delta = false
    var audio: ((ArraySlice<UInt8>) -> Void)?
    var packet: (() -> Void)?
    func feed(_ bytes: [UInt8], onFrame: ([UInt8]) -> Void) {
        buffer += bytes
        var pos = 0
        while buffer.count-pos >= 4 {
            guard buffer[pos]==71, buffer[pos+1]==66, buffer[pos+3]==49 else { pos += 1; continue }
            let kind=buffer[pos+2]
            if delta && kind==70 {
                packet?()
                if rows.count==160 { onFrame(pixels) }
                pos+=4;continue
            }
            if buffer.count-pos<5 { break }
            if delta && kind==83 && buffer[pos+4]==32 {
                if buffer.count-pos<37 { break }
                audio?(buffer[pos+5..<pos+37]);packet?();pos+=37;continue
            }
            guard kind==65 else { pos+=1;continue }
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
            if delta || row==next {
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
                rows.insert(row);packet?()
                if !delta && next==160 { onFrame(pixels) }
            } else { next=160 }
            pos=i
        }
        buffer.removeFirst(pos)
    }
}
final class PadButton: NSButton {
    var press: ((Bool)->Void)?
    override func mouseDown(with event:NSEvent) {
        press?(true);defer {press?(false)}
        super.mouseDown(with:event)
    }
}
final class Studio: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let win=NSWindow(contentRect:NSMakeRect(0,0,660,540),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    let ports=NSPopUpButton(), connect=NSButton(), save=NSButton()
    let state=NSTextField(labelWithString:"Подключите Tang Nano 20K через USB-C.")
    let screen=NSImageView(), audio=StreamAudio()
    let soundButton=NSButton(), metric=NSTextField(labelWithString:"— FPS"), linkLabel=NSTextField(labelWithString:"USB не подключён")
    var speed=115200, muted=false, gotPacket=false, generation=0, audioStarted=false
    let programButton=NSButton(title:"Прошить плату…",target:nil,action:nil)
    let romButton=NSButton(title:"Загрузить игру…",target:nil,action:nil)
    var programming=false
    var logWindow:NSWindow?
    var lastMetric=Date(), intervalFrames=0, snapshotSaved=false
    var fd:Int32 = -1, old=termios(), source:DispatchSourceRead?, timer:Timer?, frames=Frames()
    var last:CGImage?, total=0, held=Set<String>()
    let keys:[UInt16:String]=[126:"U",125:"D",123:"L",124:"R",7:"A",6:"B",12:"Q",14:"E",36:"T",46:"M",120:"X"]
    func applicationDidFinishLaunching(_ note:Notification) {
        NSApp.setActivationPolicy(.regular)
        win.title="Open Pocket GBA Studio"; win.delegate=self;win.minSize=NSMakeSize(520,440)
        win.appearance=NSAppearance(named:.darkAqua)
        win.titlebarAppearsTransparent=true
        win.backgroundColor=NSColor(srgbRed:0.11,green:0.10,blue:0.16,alpha:1)
        win.setContentSize(NSMakeSize(900,620));win.minSize=NSMakeSize(720,520)
        let root=NSStackView();root.wantsLayer=true;root.layer?.backgroundColor=win.backgroundColor.cgColor
        root.orientation = .vertical;root.spacing=16;root.alignment = .leading
        root.edgeInsets=NSEdgeInsets(top:20,left:24,bottom:20,right:24)
        func label(_ text:String,_ size:CGFloat,_ bold:Bool=false)->NSTextField {
            let item=NSTextField(labelWithString:text)
            item.font = .systemFont(ofSize:size,weight:bold ? .bold : .regular)
            item.textColor=bold ? .labelColor : .secondaryLabelColor
            return item
        }
        let title=label("Open Pocket",32,true)
        let edition=label("GBA",15,true)
        edition.textColor=NSColor(srgbRed:0.66,green:0.94,blue:0.79,alpha:1)
        let header=NSStackView(views:[title,edition,NSView(),metric])
        metric.font = .monospacedDigitSystemFont(ofSize:16,weight:.semibold)
        root.addArrangedSubview(header)
        let refresh=NSButton(image:NSImage(systemSymbolName:"arrow.clockwise",accessibilityDescription:"Обновить порты")!,target:self,action:#selector(scan))
        connect.title="Подключить";connect.target=self;connect.action=#selector(toggle)
        connect.bezelColor=NSColor(srgbRed:0.25,green:0.55,blue:0.42,alpha:1)
        save.title="Сохранить PNG";save.target=self;save.action=#selector(png);save.isEnabled=false
        soundButton.title="Звук включён";soundButton.target=self;soundButton.action=#selector(toggleSound)
        romButton.target=self;romButton.action=#selector(loadROM)
        programButton.target=self;programButton.action=#selector(programBoard)
        let side=NSStackView();side.orientation = .vertical;side.alignment = .leading;side.spacing=12
        for item in [label("Подключение",17,true),ports,NSStackView(views:[connect,refresh]),linkLabel,programButton,romButton,
                     NSBox(),label("Трансляция",17,true),soundButton,save,NSBox(),label("Управление",17,true),
                     label("Стрелки   Крестовина",13),label("X / Z         A / B",13),label("Q / E         L / R",13),
                     label("M              Меню",13),label("Enter        Start",13),label("Shift          Select",13)] as [NSView] {
            if let rule=item as? NSBox {rule.boxType = .separator;rule.widthAnchor.constraint(equalToConstant:170).isActive=true}
            side.addArrangedSubview(item)
        }
        let surface=NSColor(srgbRed:0.27,green:0.24,blue:0.35,alpha:1)
        for button in [refresh,save,soundButton,programButton,romButton] {button.bezelColor=surface}
        ports.bezelColor=surface
        let padBar=NSStackView()
        func padKey(_ title:String,_ symbol:String,_ tip:String)->PadButton {
            let b=PadButton();b.title=title;b.bezelStyle = .rounded;b.bezelColor=surface;b.toolTip=tip
            b.setButtonType(.momentaryPushIn);b.press={ [weak self] down in self?.key(symbol,down) }
            return b
        }
        let dpad=NSStackView(views:[padKey("←","L","Влево"),padKey("↑","U","Вверх"),padKey("↓","D","Вниз"),padKey("→","R","Вправо")])
        let actions=NSStackView(views:[padKey("B","B","Назад · Z"),padKey("A","A","Выбрать · X")])
        padBar.addArrangedSubview(dpad);padBar.addArrangedSubview(NSView());padBar.addArrangedSubview(actions)
        let display=NSStackView(views:[screen,padBar]);display.orientation = .vertical;display.spacing=10
        padBar.widthAnchor.constraint(equalTo:display.widthAnchor).isActive=true
        screen.widthAnchor.constraint(equalTo:display.widthAnchor).isActive=true
        linkLabel.font = .monospacedSystemFont(ofSize:11,weight:.regular)
        screen.imageScaling = .scaleProportionallyUpOrDown;screen.wantsLayer=true
        screen.layer?.backgroundColor=NSColor(srgbRed:0.045,green:0.052,blue:0.073,alpha:1).cgColor
        screen.layer?.cornerRadius=16;screen.layer?.borderWidth=1
        screen.layer?.borderColor=NSColor(white:0.35,alpha:0.6).cgColor
        screen.layer?.magnificationFilter = .nearest
        let body=NSStackView(views:[display,side]);body.spacing=20;body.alignment = .centerY
        side.widthAnchor.constraint(equalToConstant:200).isActive=true
        root.addArrangedSubview(body);root.addArrangedSubview(state)
        state.font = .monospacedSystemFont(ofSize:12,weight:.regular)
        win.contentView=root
        win.setContentSize(NSMakeSize(900,620))
        for item in [header,body] {item.widthAnchor.constraint(equalTo:root.widthAnchor,constant:-48).isActive=true}
        body.heightAnchor.constraint(equalTo:root.heightAnchor,constant:-140).isActive=true
        display.heightAnchor.constraint(equalTo:body.heightAnchor).isActive=true
        display.widthAnchor.constraint(equalTo:body.widthAnchor,constant:-220).isActive=true
        scan();win.center();win.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        if let arg=CommandLine.arguments.firstIndex(of:"--connect"),arg+1<CommandLine.arguments.count {
            let name=(CommandLine.arguments[arg+1] as NSString).lastPathComponent
            if ports.itemTitles.contains(name) {ports.selectItem(withTitle:name);toggle()}
        }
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
    func key(_ k:String,_ down:Bool){guard fd>=0 else{return};if down {if held.insert(k).inserted{send(k)}}else if held.remove(k) != nil {send(k.lowercased())}}
    func windowDidResignKey(_ n:Notification){held.removeAll();send("0")}
    func stop(_ message:String){
        generation+=1;timer?.invalidate();timer=nil;source?.cancel();source=nil;audio.stop();audioStarted=false;linkLabel.stringValue="USB не подключён";metric.stringValue="— FPS"
        if fd>=0 {send("0!");tcdrain(fd);tcsetattr(fd,TCSANOW,&old);Darwin.close(fd);fd = -1}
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
        generation+=1;let session=generation
        frames.delta=true;gotPacket=false;lastMetric=Date();intervalFrames=0
        frames.packet={ [weak self] in self?.gotPacket=true }
        frames.audio={ [weak self] samples in
            guard let s=self else{return}
            if !s.audioStarted {
                s.audioStarted=true
                do {try s.audio.start(rate:s.speed==115200 ? 4000 : 16000);s.audio.mute(s.muted)}
                catch {s.soundButton.title="Аудиовыход недоступен"}
            }
            s.audio.append(samples)
        }
        send("0W");tcdrain(fd)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.12) { [weak self] in
            guard let s=self,s.generation==session else{return}
            var rate: UInt=1500000
            if ioctl(s.fd,0x80045402,&rate)==0 {s.speed=1500000;s.send("J")}
            s.after(1.0,session) {
                if s.gotPacket {s.keepAlive();return}
                s.after(1.5,session) {
                    var normal:UInt=115200;_ = ioctl(s.fd,0x80045402,&normal)
                    s.speed=115200;tcflush(s.fd,TCIFLUSH);s.frames.buffer.removeAll();s.send("J")
                    s.after(0.9,session) {
                        if !s.gotPacket {s.frames.delta=false;s.send("V")}
                        s.keepAlive()
                    }
                }
            }
        }
    }
    func after(_ seconds:Double,_ session:Int,_ work:@escaping ()->Void) {
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds) { [weak self] in
            if self?.generation==session {work()}
        }
    }
    func keepAlive(){
        send("~");timer=Timer.scheduledTimer(withTimeInterval:0.6,repeats:true){[weak self] _ in
            guard let s=self else{return};s.send(s.frames.delta ? "~" : "~V")
        }
    }
    @objc func toggleSound(){
        muted.toggle();audio.mute(muted);soundButton.title=muted ? "Звук выключен" : "Звук включён"
    }
    func receive(){
        var buf=[UInt8](repeating:0,count:8192)
        let n=Darwin.read(fd,&buf,buf.count)
        if n<=0 {if n==0 || (errno != EAGAIN && errno != EINTR){stop("USB отключён")};return}
        frames.feed(Array(buf.prefix(n))) { bytes in
            let provider=CGDataProvider(data:Data(bytes) as CFData)!
            guard let img=CGImage(width:240,height:160,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:960,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent) else{return}
            self.last=img;self.screen.image=NSImage(cgImage:img,size:NSMakeSize(480,320));self.total+=1;self.save.isEnabled=true
            self.intervalFrames+=1
            let elapsed=Date().timeIntervalSince(self.lastMetric)
            if elapsed>=1 {self.metric.stringValue=String(format:"%.1f FPS",Double(self.intervalFrames)/elapsed);self.intervalFrames=0;self.lastMetric=Date()}
            self.linkLabel.stringValue=self.speed==1500000 ? "USB · 1,5 Мбод" : "USB · 115,2 кбод"
            self.state.stringValue="240 × 160   ·   "+(self.frames.delta ? "Обновление изменённых строк" : "Полный кадр")
            if !self.frames.delta {self.send("V")}
            if !self.snapshotSaved,self.total>=8,self.intervalFrames==0,let arg=CommandLine.arguments.firstIndex(of:"--snapshot"),arg+1<CommandLine.arguments.count,
               let view=self.win.contentView,let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                self.snapshotSaved=true;view.cacheDisplay(in:view.bounds,to:bitmap)
                try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:CommandLine.arguments[arg+1]))
            }
        }
    }
    @objc func programBoard(){
        guard !programming else {return}
        guard let port=ports.titleOfSelectedItem,let serial=Programmer.serial(for:port) else {
            state.stringValue="Выберите USB-порт Tang Nano 20K.";return
        }
        var selectedFile: URL?
        if let bundled=Bundle.main.url(forResource:"open-pocket-gba",withExtension:"fs") {
            let source=NSAlert();source.messageText="Выберите прошивку"
            let bios=(try? String(contentsOf:Bundle.main.resourceURL!.appendingPathComponent("firmware-bios.txt"),encoding:.utf8)) ?? "BIOS встроенной сборки"
            source.informativeText="В комплекте — Open Pocket GBA · "+bios+". Для своей сборки выберите файл .fs."
            source.addButton(withTitle:"Из комплекта Studio");source.addButton(withTitle:"Выбрать файл…");source.addButton(withTitle:"Отмена")
            switch source.runModal() {
                case .alertFirstButtonReturn:selectedFile=bundled
                case .alertSecondButtonReturn:break
                default:return
            }
        }
        if selectedFile==nil {
            let picker=NSOpenPanel()
            picker.allowedContentTypes=[UTType(filenameExtension:"fs") ?? .data];picker.allowsMultipleSelection=false
            picker.title="Выберите битстрим для Tang Nano 20K"
            guard picker.runModal() == .OK else{return}
            selectedFile=picker.url
        }
        guard let file=selectedFile else{return}
        let choice=NSAlert();choice.messageText="Прошить Tang Nano 20K?"
        choice.informativeText="Файл "+file.lastPathComponent+" · плата "+serial+"\nSRAM действует до выключения питания. Flash заменяет текущую загрузочную прошивку."
        choice.addButton(withTitle:"Загрузить в SRAM");choice.addButton(withTitle:"Отмена")
        choice.addButton(withTitle:"Записать во Flash…")
        let answer=choice.runModal()
        guard answer == .alertFirstButtonReturn || answer == .alertThirdButtonReturn else{return}
        let flash=answer == .alertThirdButtonReturn
        if flash {
            let confirm=NSAlert();confirm.alertStyle = .warning;confirm.messageText="Заменить загрузочную прошивку?"
            confirm.informativeText=file.lastPathComponent+" будет записан во Flash платы "+serial+". Оставьте плату подключённой до завершения проверки."
            confirm.addButton(withTitle:"Отмена");confirm.addButton(withTitle:"Записать и проверить")
            guard confirm.runModal() == .alertSecondButtonReturn else{return}
        }
        executeProgramming(file:file,port:port,serial:serial,flash:flash,rom:nil)
    }
    @objc func loadROM(){
        guard !programming,let port=ports.titleOfSelectedItem,let serial=Programmer.serial(for:port),
              let firmware=Bundle.main.url(forResource:"open-pocket-gba",withExtension:"fs") else {
            state.stringValue="Выберите плату и установите Studio с прошивкой в комплекте.";return
        }
        let picker=NSOpenPanel();picker.allowedContentTypes=[UTType(filenameExtension:"gba") ?? .data]
        picker.title="Сохранить игру в Tang Nano 20K";picker.allowsMultipleSelection=false
        guard picker.runModal() == .OK,let file=picker.url else{return}
        do {
            let image=try Programmer.romImage(file)
            let confirm=NSAlert();confirm.messageText="Сохранить "+file.lastPathComponent+" на плате?"
            confirm.informativeText="Игра и прошивка Studio будут записаны во Flash платы "+serial+". Предыдущий сохранённый ROM будет заменён. При включении игра загрузится автоматически."
            confirm.addButton(withTitle:"Отмена");confirm.addButton(withTitle:"Сохранить и проверить")
            guard confirm.runModal() == .alertSecondButtonReturn else{return}
            executeProgramming(file:firmware,port:port,serial:serial,flash:true,rom:image)
        }catch {state.stringValue=error.localizedDescription}
    }
    func executeProgramming(file:URL,port:String,serial:String,flash:Bool,rom:Data?){
        let reconnect=fd>=0
        if reconnect {stop("UART освобождён для программирования")}
        programming=true;romButton.isEnabled=false;programButton.isEnabled=false;connect.isEnabled=false;ports.isEnabled=false
        let panel=NSWindow(contentRect:NSMakeRect(0,0,640,360),styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false;panel.title=flash ? "Запись Flash" : "Загрузка в SRAM"
        let scroll=NSScrollView();let text=NSTextView()
        text.isEditable=false;text.font = .monospacedSystemFont(ofSize:12,weight:.regular)
        scroll.documentView=text;scroll.hasVerticalScroller=true;text.isVerticallyResizable=true
        text.autoresizingMask=[.width];panel.contentView=scroll;panel.center();panel.makeKeyAndOrderFront(nil)
        logWindow=panel;state.stringValue=panel.title+" · "+file.lastPathComponent
        DispatchQueue.global(qos:.userInitiated).async {
            let result: String
            do {
                let log: (String)->Void = { chunk in
                    DispatchQueue.main.async {
                        text.textStorage?.append(NSAttributedString(string:chunk))
                        text.scrollToEndOfDocument(nil)
                    }
                }
                let code=try rom.map {try Programmer.installROM(image:$0,firmware:file,serial:serial,output:log)} ?? Programmer.run(file:file,serial:serial,flash:flash,output:log)
                result=code==0 ? (rom != nil ? "Игра сохранена во Flash и проверена" : flash ? "Flash записана и проверена" : "Битстрим загружен в SRAM") : "Ошибка загрузчика · код "+String(code)
            } catch {result=error.localizedDescription}
            DispatchQueue.main.async {
                self.programming=false;self.romButton.isEnabled=true;self.programButton.isEnabled=true;self.connect.isEnabled=true;self.ports.isEnabled=true
                self.state.stringValue=result;panel.title=result;self.scan()
                if reconnect && self.ports.itemTitles.contains(port) {self.ports.selectItem(withTitle:port);self.toggle()}
            }
        }
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {programming ? .terminateCancel : .terminateNow}
    func windowShouldClose(_ sender:NSWindow)->Bool {!programming}
    @objc func png(){guard let image=last else{return};let panel=NSSavePanel();panel.nameFieldStringValue="open-pocket-gba.png"
        if panel.runModal() == .OK,let url=panel.url {do{try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])?.write(to:url)}catch{state.stringValue=error.localizedDescription}}
    }
    func applicationWillTerminate(_ n:Notification){stop("USB отключён")}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.count==4 && CommandLine.arguments[1]=="--program-sram" {
    guard let serial=Programmer.serial(for:CommandLine.arguments[2]) else{exit(2)}
    do {let code=try Programmer.run(file:URL(fileURLWithPath:CommandLine.arguments[3]),serial:serial,flash:false){print($0,terminator:"")};exit(code)}
    catch {fputs(error.localizedDescription+"\n",stderr);exit(1)}
}
if CommandLine.arguments.count==5 && CommandLine.arguments[1]=="--install-rom" {
    guard let serial=Programmer.serial(for:CommandLine.arguments[2]) else{exit(2)}
    do {
        let image=try Programmer.romImage(URL(fileURLWithPath:CommandLine.arguments[3]))
        let code=try Programmer.installROM(image:image,firmware:URL(fileURLWithPath:CommandLine.arguments[4]),serial:serial){print($0,terminator:"")};exit(code)
    }catch{fputs(error.localizedDescription+"\n",stderr);exit(1)}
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
