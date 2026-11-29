import Foundation
import SwiftUI
import Combine
import CoreLocation
import AudioToolbox

@MainActor final class Dashboard: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published var experience=Store.load("experience.json",ExperiencePreferences())
    @Published var activePage=0;@Published var showTPMS=false;@Published var unavailable=Set<String>();@Published var advertisedPIDs=Set<String>()
    @Published var recordStarted:Date?;@Published var recordingSeconds:Double=0;@Published var connectionStage="Desconectado"
    private var recordTick=Date.distantPast;private var retry:Task<Void,Never>?;private var retryCount=0
    @Published var prefs=Store.load("preferences.json",Preferences())
    @Published var transmissionAutomatic=false;@Published var fullShiftVisible=false;@Published var connected=false;@Published var connecting=false;@Published var busy=false;@Published var actionRunning=false
    @Published var showBLEPicker=false
    @Published var status="Pronto para conectar";@Published var message:String?;@Published var error:String?
    @Published var readings:[String:Reading]=[:];@Published var extrema:[String:(Double,Double)]=[:];@Published var series:[String:[TracePoint]]=[:]
    @Published var faults:[Fault]=[];@Published var faultsRead=false;@Published var faultDate:Date?;@Published var tpmsNotice=""
    @Published var sessions=Store.load("sessions.json",[SessionInfo]());@Published var events=Store.load("alarms.json",[Event]())
    @Published var captures=Store.load("captures.json",[Capture]());@Published var trips=Store.load("trips.json",[Trip]());@Published var currentTrip:Trip?
    @Published var learning:LearningState?=Store.load("learning.json",Optional<LearningState>.none)
    @Published var profile:Profile=Catalog.generic;@Published var share:URL?;@Published var samples=0
    @Published var moduleReadings:[String:[String:Reading]]=[:];@Published var moduleFaults:[String:[Fault]]=[:]
    let elm=ELMTransport();let sound=SoundPlayer();var catalog:Catalog?;var session:PSASession?
    private var worker:Task<Void,Never>?;private var pending:[Operation]=[];private var stopRequested=false;private var disconnectRequested=false
    private var seenFaults=Set<String>();private var dtcBaseline=false
    private var canGeneric=true
    private var lastTelemetry=Date.distantPast
    private var recordingSession:SessionInfo?;private var lastRecord=Date.distantPast;private var lastFault=Date.distantPast;private var lastModule=Date.distantPast
    private var activeAlarm:[String:String]=[:];private var alarmStarted:[String:TimeInterval]=[:];private var alarmPersisted=Date.distantPast;private var lastAlarm:[String:Date]=[:];private var lastShift=false
    private var backgroundTask:UIBackgroundTaskIdentifier = .invalid
    private var previousTripAt:Date?;private var previousSpeed:Double?;private var previousFuel:Double?;private var location=CLLocationManager()
    private var cancellable:AnyCancellable?
    enum Operation {case faults,clear,capture(String,Bool),routine(Routine,Int?),learning, module(Int,String)}
    override init(){super.init();location.delegate=self;do{let c=try Catalog();catalog=c;profile=c.profiles.first{$0.name==prefs.profile} ?? Catalog.generic;ensureDefaults()}catch{self.error="Catálogo indisponível: "+error.localizedDescription};cancellable=elm.objectWillChange.sink{[weak self] _ in self?.objectWillChange.send()}
        // Migrate the former voltage-only discovery layout once, preserving later user choices.
        if !UserDefaults.standard.bool(forKey:"OBDDiscoveryLayout3.2.25") {
            for orientation in [false,true] {
                let key="OBD-II"+(orientation ? ":landscape":":portrait")
                if let old=prefs.layouts[key],Set(old.selected).isSubset(of:["42"]){prefs.layouts[key]=Self.defaults(Catalog.generic.usable,orientation)}
            }
            UserDefaults.standard.set(true,forKey:"OBDDiscoveryLayout3.2.25");save()
        }
        // Persisted active alarms are closed after an interrupted process.
        for i in events.indices where events[i].end==nil{events[i].end=Date();events[i].reason="Aplicativo interrompido"}
    }
    var profiles:[Profile]{catalog?.profiles ?? [Catalog.generic]}
    var params:[Param]{profile.usable + (prefs.tpms && profile.category==0 && profile.name != "OBD-II" ? Catalog.tpms.usable:[])}
    var routines:[Routine]{catalog?.actions[profile.name] ?? []}
    var rpm:Reading? {guard connected else{return nil};return readings[profile.name=="OBD-II" ? "0C":"Revs"].flatMap{Date().timeIntervalSince($0.at)>=0 && Date().timeIntervalSince($0.at)<=1.5 ? $0:nil}}
    func fresh(_ key:String)->Reading?{guard connected || connecting else{return nil};return readings[key].flatMap{$0.fresh && !unavailable.contains(key) ? $0:nil}}
    func save(){do{try Store.save(prefs,"preferences.json");try Store.save(experience,"experience.json")}catch{self.error="Não foi possível salvar as configurações: "+error.localizedDescription}}
    func selectProfile(_ name:String){guard !connected && !connecting else{return};prefs.profile=name;profile=profiles.first{$0.name==name} ?? Catalog.generic;readings=[:];faults=[];faultsRead=false;ensureDefaults();save()}
    func layout(_ landscape:Bool)->LayoutConfig{prefs.layouts[profile.name+(landscape ? ":landscape":":portrait")] ?? Self.defaults(params,landscape)}
    func setLayout(_ config:LayoutConfig,_ landscape:Bool){
        let previous=layout(landscape)
        let other=config.sharingChangedAlarms(from:previous,to:layout(!landscape))
        prefs.layouts[profile.name+(landscape ? ":landscape":":portrait")]=config
        prefs.layouts[profile.name+(landscape ? ":portrait":":landscape")]=other
        save()
    }
    func meters()->[Meter]{prefs.meters[profile.name] ?? [Meter(key:profile.name=="OBD-II" ? "0C":"Revs",maximum:6000),Meter(key:profile.name=="OBD-II" ? "05":"Coolant",maximum:140),Meter(key:profile.name=="OBD-II" ? "0B":"TurboPress",maximum:profile.name=="OBD-II" ? 255:3000)]}
    func updateTPMS(){
        if prefs.tpms && profile.category==0 && profile.name != "OBD-II" {for landscape in [false,true]{var config=layout(landscape);for p in Catalog.tpms.usable where !config.selected.contains(p.label){config.selected.append(p.label);config.tiles[p.label]=Tile(span:landscape ? 2:1,maximum:Double(p.limit))};setLayout(config,landscape)}}
        save()
    }
    func ensureDefaults(){for landscape in [false,true]{let key=profile.name+(landscape ? ":landscape":":portrait");if prefs.layouts[key]==nil{prefs.layouts[key]=Self.defaults(params,landscape)}}}
    static let cardRows=[["Gear","FuelLevel","ExternalTemp","IntakeAirPressInstr","IntakeAirPress"],["FuelPressInstr","FuelPress","FuelPressReg","AlternatorTemp","AlternatorCurrent","ECUtemp"],["UpO2Volt","DownO2Volt","UpO2Heat","DownO2Heat","UpMixCorr","DownMixCorr"]]
    static let pressureBars=["Revs","TurboInstr","TurboPress","OilPressInstr","OilPress"]
    static let textRows=["AirFlowInstr","AirFlow","ThrottleAngleInstr","ThrottleAngle","InCamDephaserInstr","InCamDephaser","InCamDephaserValve","TorqIgnAdvInstr","TorqIgnAdv","TorqAirFlowInstr","TorqAirFlow","TorqLost","TurboWastegate","TurboBlowOff"]
    static let lowerBars=["AccelPedalPos","AlternatorCharge","OilPumpValve"]
    static let lowerText=["KnockSensor","KnockSensorThr","Errors"]
    static func defaults(_ params:[Param],_ landscape:Bool)->LayoutConfig {
        let reference=params.contains{$0.label=="Revs"};let order=cardRows.flatMap{$0}+pressureBars+textRows+lowerBars+lowerText
        let selected=reference ? order.filter{k in params.contains{$0.label==k}}+params.filter{$0.label.hasPrefix("P_")}.map{$0.label}:params.map{$0.label}
        let columns=landscape ? 12:6;var result=LayoutConfig(columns:columns,selected:selected)
        for p in params {
            let card = (!reference && p.label != "0C") || cardRows.flatMap{$0}.contains(p.label) || p.label.hasPrefix("P_")
            let style=card ? "card" : pressureBars.contains(p.label) || lowerBars.contains(p.label) || p.label=="0C" ? "bar":"text"
            let span=style != "card" ? columns : landscape ? (["IntakeAirPressInstr","IntakeAirPress"].contains(p.label) ? 3:2) : p.label=="IntakeAirPress" ? 2:1
            result.tiles[p.label]=Tile(style:style,span:span,minimum:0,maximum:Double(max(1,p.limit)),fontSize:landscape ? 12:16)
        }
        return result
    }
    func display(_ p:Param,_ reading:Reading?)->(String,String,Double?) {
        guard let reading=reading else{return("—",p.unit,nil)}
        guard let raw=reading.value else{return(reading.display,p.unit,nil)}
        let source=relativeReading(p,reading)
        let (value,unit)=Units.convert(source.value ?? raw,unit:p.unit,celsius:prefs.celsius,km:prefs.km,pressure:prefs.pressure)
        let changed=unit != p.unit || source.value != reading.value
        return(changed ? number(value,unit=="psi" || unit=="bar" ? 2:1):reading.display,unit,value)
    }
    func enterBackground(){
        save()
        guard connected || connecting else{return}
        if actionRunning{stopRequested=true;disconnectRequested=true}
        if backgroundTask == .invalid {backgroundTask=UIApplication.shared.beginBackgroundTask(withName:"FrenchDiag finish connection"){[weak self] in self?.disconnect()}}
    }
    func enterForeground(){if backgroundTask != .invalid{UIApplication.shared.endBackgroundTask(backgroundTask);backgroundTask = .invalid};autoConnect()}
    func autoConnect(){if prefs.autoConnect && !connected && !connecting{connect()}}
    func connect(){
        retry?.cancel();retry=nil
        guard !connected && !connecting,let catalog=catalog else{return};error=nil;message=nil
        if prefs.transport=="BLE" && UUID(uuidString:prefs.bleID)==nil{showBLEPicker=true;status="Selecione o adaptador Bluetooth";return}
        connecting=true;status="Buscando adaptador";connectionStage="Buscando adaptador";stopRequested=false;disconnectRequested=false
        worker=Task {
            do {
                elm.writeUUID=prefs.bleWrite;elm.notifyUUID=prefs.bleNotify
                if prefs.transport=="Wi-Fi"{guard let port=UInt16(prefs.port),port>0,!prefs.host.isEmpty else{throw AppError("Endereço ou porta inválidos.")};try await elm.connectWiFi(host:prefs.host,port:port)}
                else{guard let id=UUID(uuidString:prefs.bleID) else{throw AppError("Selecione um adaptador BLE.")};try await elm.connectBLE(id)}
                connectionStage="Conectando à central";status=connectionStage
                if prefs.profile=="OBD-II" {
                    _ = try await elm.command("ATZ",timeout:8)
                    for cmd in ["ATE0","ATL0","ATS0","ATH0","ATSP0","ATCAF1"]{let response=try await elm.command(cmd);try require(response.uppercased().contains("OK"),"O adaptador rejeitou \(cmd).")}
                    let raw=try await elm.command("0100",timeout:12,recoverTimeout:true)
                    var supported=Decoder.supported(raw,base:0) ?? []
                    if let next=Decoder.supported(try await elm.command("0120",timeout:3,recoverTimeout:true),base:0x20){supported.formUnion(next)}
                    if let next=Decoder.supported(try await elm.command("0140",timeout:3,recoverTimeout:true),base:0x40){supported.formUnion(next)}
                    let proto=try await elm.command("ATDPN");let compact=proto.replacingOccurrences(of:">",with:"").trimmingCharacters(in:.whitespacesAndNewlines).uppercased();let value=compact.hasPrefix("A") ? String(compact.dropFirst()):compact
                    try require(value.count==1 && "123456789ABC".contains(value),"Protocolo OBD-II não identificado pelo ELM.")
                    canGeneric="6789ABC".contains(value);if profile.name != "OBD-II"{readings=[:]};profile=Catalog.generic;advertisedPIDs=supported;session=nil
                }else {
                    let selected=profiles.first{$0.name==prefs.profile};let cat=selected?.category ?? prefs.category
                    let psa=PSASession(elm,catalog);session=psa;status="Preparando protocolo PSA…";try await psa.setup(category:cat,protocolName:prefs.protocolName)
                    let detected:Profile?
                    if cat==9{detected=nil}else{detected=try await psa.identify(maximumQueries:selected == nil ? 5:1)}
                    try require(selected==nil || detected==nil || selected?.name==detected?.name,"A ECU identificada difere do perfil selecionado. Confira a configuração.")
                    guard let active=selected ?? detected else{throw AppError("ECU não identificada. Selecione o perfil correto manualmente.")};if profile.name != active.name{readings=[:]};profile=active
                }
                ensureDefaults();unavailable=Set(profile.usable.map{$0.label});extrema=[:];series=[:];faults=[];faultsRead=false;transmissionAutomatic=false;seenFaults=[];dtcBaseline=false;moduleReadings=[:];moduleFaults=[:];samples=0
                let commands=Array(Set(profile.usable.filter{!$0.command.hasPrefix("17") && !$0.command.hasPrefix("19")}.map{$0.command})).sorted()

                for cmd in commands{try await readGroup(cmd);if profile.name != "OBD-II" && profile.usable.contains(where:{!unavailable.contains($0.label) && readings[$0.label]?.fresh==true && readings[$0.label]?.value != nil}){break}}
                try require(profile.usable.contains{!unavailable.contains($0.label) && readings[$0.label]?.fresh==true && readings[$0.label]?.value != nil},"O adaptador respondeu, mas não retornou parâmetros válidos deste perfil.")
                connected=true;connecting=false;lastTelemetry=Date();retryCount=0;connectionStage="Conectado";updateConnectionSummary();UIApplication.shared.isIdleTimerDisabled=true
                var index=0;var priorityIndex=0;var tpmsIndex=0;var tpmsAt=Date.distantPast;var misses=0;var tpmsWasEnabled=prefs.tpms
                while !Task.isCancelled && !disconnectRequested {
                    if !pending.isEmpty {let op=pending.removeFirst();do{try await execute(op)}catch{self.error=error.localizedDescription};busy=false;actionRunning=false;stopRequested=false;if disconnectRequested{break}}
                    if !commands.isEmpty {
                        let keys=pollingKeys()
                        let priority=commands.filter{cmd in profile.usable.contains{$0.command==cmd && keys.contains($0.label)}}
                        // Four foreground groups followed by one background group; RPM shares the queue.
                        let cmd:String
                        if index%5 != 4 && !priority.isEmpty{cmd=priority[priorityIndex%priority.count];priorityIndex+=1}
                        else{cmd=commands[(index/5)%commands.count]}
                        index+=1;try await readGroup(cmd);updateConnectionSummary();try require(Date().timeIntervalSince(lastTelemetry)<20,"O scanner responde, mas a central está sem novas leituras há 20 segundos. Confira ignição, perfil e cabo OBD.")
                    }
                    if prefs.tpms != tpmsWasEnabled{misses=0;tpmsWasEnabled=prefs.tpms;tpmsNotice=""}
                    if prefs.tpms && showTPMS && profile.category==0 && session != nil && prefs.protocolName=="CAN" && misses<8 && Date().timeIntervalSince(tpmsAt)>0.75 {
                        let p=Catalog.tpms.usable[tpmsIndex%8];tpmsIndex+=1
                        do{let r=try await session!.tpms(p);publish(p,r);misses=r==nil ? misses+1:0;tpmsNotice=misses>=8 ? "TPMS sem resposta. ECU continua ativa. Desative e reative TPMS para tentar novamente.":r==nil ? "Sem resposta para "+p.title:""}catch{tpmsNotice="TPMS pausado: "+error.localizedDescription;misses=8};tpmsAt=Date()
                    }
                    if prefs.dtcMonitor && profile.category != 9 && Date().timeIntervalSince(lastFault)>=max(15,prefs.dtcInterval){do{try await readFaults()}catch{self.error="Monitor de falhas: "+error.localizedDescription};lastFault=Date()}
                    if !moduleReadings.isEmpty && session != nil && profile.category==0 && Date().timeIntervalSince(lastModule)>5 {
                        for name in moduleReadings.keys.sorted(){if let p=profiles.first(where:{$0.name==name}){try await readModule(p)}};lastModule=Date()
                    }
                    recordIfNeeded();sampleTrip();evaluateAlarms();try await Task.sleep(nanoseconds:experience.reducedEffects ? 70_000_000:30_000_000)
                }
            }catch{if !Task.isCancelled{self.error=connectionStage+": "+error.localizedDescription}}
            finishConnection()
        }
    }
    func readGroup(_ cmd:String) async throws {
        let list=profile.usable.filter{$0.command==cmd};let raw:String
        if let session=session{raw=try await session.request(cmd)}else{raw=try await elm.command(cmd,timeout:3,recoverTimeout:true)}
        for p in list {
            let result:Reading?
            if profile.name=="OBD-II" {result=Decoder.pid(raw,p.label).map{Reading(value:$0,display:number($0,p.label=="42" ? 2:1))}}
            else if profile.category==9 {let (payload,_)=try Decoder.tpmsPayload(raw,cmd);result=Decoder.canonical(payload,cmd).flatMap{Decoder.tpms(p,$0)}}
            else if let canonical=Decoder.canonical(raw,cmd,telemetry:true) {
                var param=p
                if p.label=="AutoSelector",canonical.hasPrefix("0562D4E7"),canonical.count==12{param.end=12}
                // No transform 16 values are shown until the ECU software version is known.
                let decoded=Decoder.decode(param,canonical,software:session?.software)
                result=param.label=="AutoSelector" && ![0.0,1.0,2.0,3.0,6.0].contains(decoded?.value ?? -1) ? nil:decoded
            }else{result=nil}
            publish(p,result)
        }
    }
    func publish(_ p:Param,_ reading:Reading?){
        guard let r=reading else{unavailable.insert(p.label);return};unavailable.remove(p.label);readings[p.label]=r;if r.value != nil{lastTelemetry=Date()}
        let positions=Set(p.enums.values)
        if !transmissionAutomatic && positions.isSuperset(of:["P","R","N","D"]),let value=r.value,let position=p.enums[String(Int(value))],(p.label=="Gear" ? ["P","D"]:["P","R","N","D","M"]).contains(position) {
            transmissionAutomatic=true
            if let selector=profile.usable.first(where:{$0.label=="AutoSelector"}){
                for landscape in [false,true]{var config=layout(landscape);if !config.selected.isEmpty && !config.selected.contains(selector.label),let index=config.selected.firstIndex(where:{["Gear","GearB","GearPos"].contains($0)}){config.selected.insert(selector.label,at:index);config.tiles[selector.label]=Tile(span:landscape ? 2:1,maximum:7);setLayout(config,landscape)}}
            }
        }
        if let value=r.value,value.isFinite{let old=extrema[p.label];extrema[p.label]=(min(old?.0 ?? value,value),max(old?.1 ?? value,value))}
        var points=series[p.label] ?? [];points.append(TracePoint(at:r.at,value:r.value));series[p.label]=Array(points.suffix(600))
    }
    func enqueue(_ op:Operation){guard connected && !busy else{error="Conecte ao veículo e aguarde a operação atual.";return};busy=true;stopRequested=false;pending.append(op)}
    func readFaults() async throws {
        let result:[Fault]?
        if let s=session {
            try require(profile.category != 9,"O perfil TPMS contém apenas leituras.")
            let cmd=profile.usable.first{$0.command.hasPrefix("19") || $0.command.hasPrefix("17")}?.command ?? (s.keepAlive=="3E00" ? "190226":"17FF00");let raw=try await s.request(cmd,timeout:10)
            result=Decoder.faults(raw,cmd,definitions:catalog?.faults(profile.name) ?? [:])
        }else{result=Decoder.genericFaults(try await elm.command("03",timeout:10),can:canGeneric)}
        guard let result=result else{throw AppError("Resposta de falhas inválida. Ausência de resposta não significa ausência de DTCs.")}
        faults=result;faultsRead=true;faultDate=Date()
        announceFaults(result.map{$0.fullCode})
    }
    func announceFaults(_ codes:[String]){
        let current=Set(codes);let added=current.subtracting(seenFaults)
        if dtcBaseline && prefs.dtcMonitor && !added.isEmpty{message="Novas falhas: "+added.sorted().joined(separator:", ");if prefs.dtcSound{sound.play(prefs.dtcTone,volume:prefs.volume)};if prefs.dtcVibration{UIImpactFeedbackGenerator(style:.heavy).impactOccurred()}}
        seenFaults.formUnion(current);dtcBaseline=true
    }
    func stationary(allowUnknown:Bool=false) async throws {
        let rpmParam=profile.usable.first{$0.label=="Revs" || $0.label=="0C"};let speedParam=profile.usable.first{["Speed","AvgFrontWheels","0D"].contains($0.label)}
        for cmd in Set([rpmParam,speedParam].compactMap{$0?.command}){try await readGroup(cmd)}
        for (param,label) in [(rpmParam,"Rotação"),(speedParam,"Velocidade")] {
            guard let p=param else{continue};guard let value=fresh(p.label)?.value else{if allowUnknown{continue};throw AppError(label+" indisponível. Não foi possível confirmar veículo e motor parados.")}
            try require(value==0,label+" diferente de zero. Imobilize o veículo, desligue o motor e mantenha a ignição ligada.")
        }
    }
    func learningValues() async throws->[String:String] {
        let list=profile.usable.filter{$0.style=="learning"};try require(!list.isEmpty,"Este perfil não declara estados LEARN.")
        for cmd in Set(list.map{$0.command}){try await readGroup(cmd)}
        let values=Dictionary(uniqueKeysWithValues:list.map{($0.label,fresh($0.label)?.display ?? "—")});try require(values.values.contains{$0 != "—"},"Estados de aprendizado indisponíveis.");return values
    }
    func execute(_ op:Operation) async throws {
        switch op {
        case .faults:try await readFaults()
        case .clear:
            try await stationary(allowUnknown:true)
            if let s=session{message=try await Operations.clear(s)}else{let raw=try await elm.command("04",timeout:15);try require(Decoder.messages(raw).contains{$0.hasPrefix("44")},"ECU não confirmou o apagamento.");message="ECU confirmou o apagamento OBD-II; monitores de emissões podem ter sido reiniciados."}
            faults=[];faultsRead=false;seenFaults=Set(moduleFaults.flatMap{module,values in values.map{module+" · "+$0.fullCode}});dtcBaseline=true;lastFault=Date()
        case .capture(let stage,let freeze):try await capture(stage,freeze:freeze)
        case .routine(let action,let oil):
            guard let s=session,routines.contains(action) else{throw AppError("Rotina não pertence ao perfil ativo.")}
            try await stationary();actionRunning=true
            if action.condition==3{learning=LearningState(profile:profile.name,action:action.name,before:try await learningValues());try Store.save(learning,"learning.json")}
            message=try await Operations.run(action,session:s,oil:oil,stop:{self.stopRequested},progress:{self.status=$0})
            if action.condition==3{learning?.phase="reset_acknowledged";try Store.save(learning,"learning.json");disconnectRequested=true}
            if action.poll=="GEAROILWRITEAM6"{disconnectRequested=true}
            status=profile.name+" · leituras ao vivo"
        case .learning:
            guard let state=learning,state.profile==profile.name,let off=state.ignitionOffAt,Date().timeIntervalSince(off)>=30 else{throw AppError("Confirme ignição desligada por 30 segundos, religue e reconecte à mesma ECU.")}
            learning?.after=try await learningValues();learning?.phase="reread_confirmed";try Store.save(learning,"learning.json");message="Estados LEARN relidos. Isso não comprova adaptação mecânica concluída."
        case .module(_,let name):guard let p=profiles.first(where:{$0.name==name}) else{throw AppError("Perfil de central inexistente.")};try await readModule(p)
        }
    }
    func ignitionOff(){guard !connected && !connecting,learning?.phase=="reset_acknowledged" else{error="Desconecte antes de confirmar a ignição desligada.";return};learning?.phase="ignition_off";learning?.ignitionOffAt=Date();do{try Store.save(learning,"learning.json")}catch{self.error=error.localizedDescription}}
    func readModule(_ target:Profile) async throws {
        guard let s=session,profile.category==0,prefs.protocolName.hasPrefix("CAN"),[1,2,4,8].contains(target.category) else{throw AppError("Leitura de central secundária requer motor PSA em CAN.")}
        var result:[String:Reading]=[:];var secondaryFaults:[Fault]?;var failure:Error?
        do {
            _ = try await s.request(s.keepAlive);try await s.restore(target.category)
            let child=PSASession(elm,catalog!);child.category=target.category
            for cmd in ["81","1003","10C0"]{let raw=try await child.request(cmd);if Decoder.body(raw,cmd) != nil{child.keepAlive=cmd=="1003" ? "3E00":"3E"}}
            // Restore host between groups to avoid letting its diagnostic session expire.
            for cmd in Set(target.usable.map{$0.command}).sorted(){
                if Date().timeIntervalSince(s.last)>1{try await s.restore(0);_ = try await s.request(s.keepAlive);try await s.restore(target.category)}
                let raw=try await child.request(cmd);if let canonical=Decoder.canonical(raw,cmd,telemetry:true){for p in target.usable where p.command==cmd {if let r=Decoder.decode(p,canonical,software:child.software){result[p.label]=r}}}
            }
            let cmd=target.usable.first{$0.command.hasPrefix("19") || $0.command.hasPrefix("17")}?.command ?? (child.keepAlive=="3E00" ? "190226":"17FF00")
            let raw=try await child.request(cmd,timeout:10)
            secondaryFaults=Decoder.faults(raw,cmd,definitions:catalog?.faults(target.name) ?? [:])
        }catch{failure=error}
        try await s.restore(0);if let failure=failure{throw failure};moduleReadings[target.name]=result
        if let codes=secondaryFaults{let baseline=moduleFaults[target.name] != nil;moduleFaults[target.name]=codes;let names=codes.map{target.name+" · "+$0.fullCode};if baseline{announceFaults(names)}else{seenFaults.formUnion(names)}}
    }
    func capture(_ stage:String,freeze:Bool) async throws {
        var values:[String:Reading]=[:];var codes:[Fault]=[]
        if freeze {
            try require(profile.name=="OBD-II","Freeze frame padrão exige o perfil OBD-II.")
            let raw=try await elm.command("020200",timeout:6)
            guard let msg=Decoder.messages(raw).first(where:{$0.hasPrefix("420200")}),msg.count>=10,let value=Int(msg.slice(6,10),radix:16),value != 0 else{throw AppError("ECU não informou freeze frame válido associado a uma falha.")}
            codes=[Fault(code:Decoder.code(value),status:"",description:"Freeze frame OBD-II",detail:"",rawCode:msg.slice(6,10),subtype:"")]
            for p in Catalog.generic.usable where (Int(p.label,radix:16) ?? 256)<=0x20 {
                let raw=try await elm.command("02"+p.label+"00",timeout:6)
                if let msg=Decoder.messages(raw).first(where:{$0.hasPrefix("42"+p.label+"00")}),let value=Decoder.pid("41"+p.label+msg.dropFirst(6),p.label){values[p.label]=Reading(value:value,display:number(value))}
            }
        }else{try await readFaults();codes=faults;for cmd in Set(profile.usable.filter{["Revs","Speed","Coolant","Battery","TurboPress","0C","05","0D","42"].contains($0.label)}.map{$0.command}){try await readGroup(cmd)};values=readings.filter{$0.value.fresh && $0.value.value != nil}}
        let capture=Capture(vehicle:prefs.vehicle,profile:profile.name,stage:stage,source:freeze ? "Freeze frame OBD-II · quadro 0":"Leituras ao vivo",faults:codes,readings:values,units:Dictionary(uniqueKeysWithValues:params.map{($0.label,$0.unit)}))
        captures.insert(capture,at:0);captures=Array(captures.prefix(100));try Store.save(captures,"captures.json");message="Captura de oficina salva."
    }
    func recordIfNeeded(){
        guard prefs.recording,Date().timeIntervalSince(lastRecord)>=max(0.2,prefs.interval) else{if !prefs.recording{recordingSession=nil;recordStarted=nil;recordTick = .distantPast};return}
        do {
            if recordingSession==nil {recordStarted=Date();recordingSeconds=0;recordTick=Date();let id=UUID().uuidString;let s=SessionInfo(id:id,profile:profile.name,filename:"session-\(id).csv");try Store.csv(["timestamp","mode","profile","parameter","value","unit","display","acquired_at","sample_time","age_ms","quality"]).write(to:Store.url(s.filename),atomically:true,encoding:.utf8);recordingSession=s;sessions.insert(s,at:0)}
            guard var current=recordingSession else{return};let at=ISO8601DateFormatter().string(from:Date())
            var text=""
            if recordTick != .distantPast{recordingSeconds+=max(0,Date().timeIntervalSince(recordTick))};recordTick=Date()
            for p in params where experience.recordAll || pollingKeys().contains(p.label) {guard let r=readings[p.label] else{continue};text+=Store.csv([String(Int64(Date().timeIntervalSince1970*1000)),"real",profile.name,p.label,r.value.map{String($0)} ?? "",p.unit,r.display,String(Int64(r.at.timeIntervalSince1970*1000)),"",String(Int(max(0,Date().timeIntervalSince(r.at)*1000))),(r.fresh && !unavailable.contains(p.label) ? r.quality:"stale")])}
            for (module,values) in moduleReadings {for (key,r) in values where r.fresh {text+=Store.csv([at,"real",module,key,r.value.map{String($0)} ?? "","",r.display,r.at.ISO8601Format(),"","",r.quality])}}
            if !text.isEmpty{let file=try FileHandle(forWritingTo:Store.url(current.filename));defer{try? file.close()};try file.seekToEnd();try file.write(contentsOf:Data(text.utf8));current.rows+=text.components(separatedBy:"\n").count-1;recordingSession=current;if let i=sessions.firstIndex(where:{$0.id==current.id}){sessions[i]=current};try Store.save(sessions,"sessions.json");samples+=1}
            lastRecord=Date()
        }catch{self.error="Erro ao gravar sessão: "+error.localizedDescription;prefs.recording=false;save()}
    }
    func exportAlarms(){do{let header=Store.csv(["id","profile","parameter","unit","limit","direction","started","ended","extreme","last","reason"]);let rows=events.map{e in Store.csv([e.id,e.profile,e.parameter,e.unit,String(e.limit),e.below ? "below":"above",e.at.ISO8601Format(),e.end?.ISO8601Format() ?? "",String(e.extreme),String(e.last),e.reason])}.joined();share=try Store.export(header+rows,"FrenchDiag-alarmes.csv")}catch{self.error=error.localizedDescription}}
    func evaluateAlarms(){
        let config=layout(false);var changed=false
        for p in params {
            let rule=config.tiles[p.label]?.alarm ?? AlarmRule();let r=fresh(p.label);let value=r?.value;let active=activeAlarm[p.label] != nil
            let on:Bool
            if let v=value,rule.enabled,connected {on=rule.below ? v<rule.limit+(active ? rule.hysteresis:0):v>rule.limit-(active ? rule.hysteresis:0)}else{on=false}
            if on,let v=value {
                if let id=activeAlarm[p.label],let index=events.firstIndex(where:{$0.id==id}){events[index].last=v;events[index].duration=max(0,ProcessInfo.processInfo.systemUptime-(alarmStarted[p.label] ?? ProcessInfo.processInfo.systemUptime));events[index].extreme=rule.below ? min(events[index].extreme,v):max(events[index].extreme,v)}
                else{var e=Event(profile:profile.name,parameter:p.label,unit:p.unit,limit:rule.limit,extreme:v,last:v,below:rule.below);let context=readings.filter{$0.value.fresh && $0.value.value != nil}.sorted{$0.key<$1.key}.prefix(16);e.context=Dictionary(uniqueKeysWithValues:context.compactMap{key,r in r.value.map{(key,$0)}});e.contextUnits=Dictionary(uniqueKeysWithValues:params.filter{e.context[$0.label] != nil}.map{($0.label,$0.unit)});events.append(e);activeAlarm[p.label]=e.id;alarmStarted[p.label]=ProcessInfo.processInfo.systemUptime;changed=true}
                if Date().timeIntervalSince(lastAlarm[p.label] ?? .distantPast)>=max(3,rule.repeatSeconds){if rule.sound{sound.play(rule.tone,volume:prefs.volume)};if rule.vibration{UIImpactFeedbackGenerator(style:.heavy).impactOccurred()};lastAlarm[p.label]=Date()}
            }else if let id=activeAlarm.removeValue(forKey:p.label),let i=events.firstIndex(where:{$0.id==id}){events[i].end=Date();events[i].duration=max(0,ProcessInfo.processInfo.systemUptime-(alarmStarted.removeValue(forKey:p.label) ?? ProcessInfo.processInfo.systemUptime));events[i].reason=connected ? "Rearmado ou leitura indisponível":"Desconectado";changed=true}
        }
        let shift=(prefs.shiftEnabled || fullShiftVisible) && (rpm?.value ?? -1)>=prefs.shiftTarget-(lastShift ? 100:0)
        if shift && !lastShift{if prefs.shiftSound{sound.play(prefs.shiftTone,volume:prefs.volume)};if prefs.shiftVibration{UIImpactFeedbackGenerator(style:.heavy).impactOccurred()}}
        lastShift=shift
        if changed || (!activeAlarm.isEmpty && Date().timeIntervalSince(alarmPersisted)>=5){let ids=Set(activeAlarm.values);let live=events.filter{ids.contains($0.id)};let ended=events.filter{!ids.contains($0.id)}.suffix(max(0,500-live.count));events=(live+ended).sorted{$0.at<$1.at};do{try Store.save(events,"alarms.json");alarmPersisted=Date()}catch{self.error=error.localizedDescription}}
    }
    func alarmOn(_ p:Param)->Bool{activeAlarm[p.label] != nil}
    func startTrip(gps:Bool){guard connected,currentTrip==nil else{error="Conecte antes de iniciar a viagem.";return};currentTrip=Trip(profile:profile.name,factor:prefs.fuelFactor);previousTripAt=nil;previousSpeed=nil;previousFuel=nil;if gps{location.requestWhenInUseAuthorization();location.desiredAccuracy=kCLLocationAccuracyBest;location.distanceFilter=5;location.startUpdatingLocation()}}
    func sampleTrip(){guard var t=currentTrip else{return};let now=Date();let dt=previousTripAt.map{now.timeIntervalSince($0)} ?? 0;if dt>0 && dt<1{return};let speed=fresh(profile.name=="OBD-II" ? "0D":"Speed")?.value;let fuel=params.first{$0.unit.lowercased()=="l/h"}.flatMap{fresh($0.label)?.value}
        if dt>0 && dt<=5{t.observed+=dt;if let s=speed,let old=previousSpeed,(0...400).contains(s){t.km+=(s+old)/2*dt/3600;t.distanceSeconds+=dt};if let f=fuel,let old=previousFuel,(0...500).contains(f){t.liters+=(f+old)/2*dt/3600*t.factor;t.fuelSeconds+=dt}}else if dt>5{t.observed+=dt}
        previousTripAt=now;previousSpeed=speed;previousFuel=fuel;currentTrip=t
    }
    func finishTrip(){guard var t=currentTrip else{return};t.ended=Date();trips.insert(t,at:0);trips=Array(trips.prefix(100));currentTrip=nil;location.stopUpdatingLocation();do{try Store.save(trips,"trips.json")}catch{self.error=error.localizedDescription}}
    func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]){guard var t=currentTrip,let l=locations.last,l.horizontalAccuracy>=0,l.horizontalAccuracy<=50,Date().timeIntervalSince(t.route.last?.at ?? .distantPast)>=5 else{return};t.route.append(RoutePoint(lat:l.coordinate.latitude,lon:l.coordinate.longitude,at:Date()));t.route=Array(t.route.suffix(20000));currentTrip=t}
    func locationManager(_ manager:CLLocationManager,didFailWithError error:Error){self.error="GPS: "+error.localizedDescription}
    func stopAction(){stopRequested=true}
    func disconnect(){retry?.cancel();retry=nil;disconnectRequested=true;if actionRunning{stopRequested=true;disconnectRequested=true;status="Encerrando rotina antes de desconectar…"}else{worker?.cancel();elm.close()}}
    func finishConnection(){if backgroundTask != .invalid{UIApplication.shared.endBackgroundTask(backgroundTask);backgroundTask = .invalid};finishTrip();elm.close();connected=false;connecting=false;busy=false;actionRunning=false;session=nil;pending=[];recordingSession=nil;recordStarted=nil;recordTick = .distantPast;status=readings.isEmpty ? "Pronto para conectar":"Desconectado · últimas leituras";connectionStage="Desconectado";UIApplication.shared.isIdleTimerDisabled=false;for id in activeAlarm.values{if let i=events.firstIndex(where:{$0.id==id}){events[i].end=Date();events[i].reason="Desconectado"}};activeAlarm=[:];try? Store.save(events,"alarms.json")
        if !disconnectRequested && prefs.autoConnect && UIApplication.shared.applicationState == .active {
            retryCount+=1;let delay=min(30,pow(2,Double(min(retryCount,5))));status="Reconectando em \(Int(delay)) s"
            if experience.lossSound{AudioServicesPlaySystemSound(1005)}
            retry=Task{try? await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000));if !Task.isCancelled{self.connect()}}
        }
    }
}
