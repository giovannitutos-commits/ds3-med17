import SwiftUI
import PhotosUI
import Charts

struct CanvasItem:Codable,Identifiable,Equatable {
    var id=UUID().uuidString;var key:String;var kind="dial";var x=0.5;var y=0.25;var size=0.48
}
struct ExperiencePreferences:Codable {
    var dockStyle="Fotos";var shortcuts=[0,1,2,3,4];var showLabels=true;var reducedEffects=false
    var dim=0.65;var recordAll=true;var lossSound=true;var introductionSeen=false;var relativePressure=true
    var canvas:[String:[CanvasItem]]=[:];var notes:[String:String]=[:]
}
struct DockDestination:Identifiable {
    var id:Int;var title:String;var icon:String;var explanation:String
    static let all:[DockDestination]=[
        .init(id:0,title:"Painel",icon:"square.grid.2x2.fill",explanation:"Acompanhe os sensores. Um toque alterna tela cheia. Dois toques abrem a personalização; mantenha pressionado para ver o menu do sensor. Valores antigos continuam visíveis com a indicação da última leitura."),
        .init(id:1,title:"Cluster",icon:"gauge.with.dots.needle.67percent",explanation:"Monte seus instrumentos. Ative Editar para arrastar elementos pela grade, ajustar tamanhos e desfazer. Retrato e paisagem guardam posições independentes."),
        .init(id:2,title:"Diagnóstico",icon:"checklist",explanation:"Consulte os DTCs e suas descrições, gráficos e centrais secundárias. Apagar um código não corrige sua causa; o aplicativo solicita confirmação antes de enviar esse comando."),
        .init(id:3,title:"Oficina",icon:"wrench.and.screwdriver.fill",explanation:"Crie relatórios antes e depois do serviço, compare capturas e consulte procedimentos disponíveis para a central. Confira as pré-condições de cada teste."),
        .init(id:4,title:"Registros",icon:"list.bullet.rectangle",explanation:"Inicie ou pause a gravação CSV, acompanhe tempo e amostras, importe sessões e exporte os arquivos para análise. Leituras vencidas levam sua idade e qualidade no CSV.")]
}
extension Dashboard {
    func pollingKeys()->Set<String> {
        if prefs.recording && experience.recordAll{return Set(params.map{$0.label})}
        var keys=activePage==1 ? Set(clusterItems(false).map{$0.key}+clusterItems(true).map{$0.key}):activePage==0 ? Set(layout(false).selected+layout(true).selected):Set(prefs.graphs)
        keys.formUnion(layout(false).tiles.filter{$0.value.alarm.enabled}.map{$0.key})
        keys.formUnion(["Revs","0C","AtmosphPress","33"])
        if keys.contains("__advance_correction__"){keys.formUnion(params.filter{$0.label.contains("AdvCorr")}.map{$0.label})}
        return keys
    }
    func updateConnectionSummary(){
        let valid=params.filter{!unavailable.contains($0.label) && readings[$0.label]?.fresh==true && readings[$0.label]?.value != nil}
        let sensors=valid.filter{!["42","Battery"].contains($0.label)}
        status=valid.isEmpty ? "Adaptador conectado · central sem novas leituras":sensors.isEmpty ? "Conectado · somente tensão recebida. Confira o perfil e a ignição.":"\(profile.name) · \(valid.count) parâmetros respondendo"
    }
    func relativeReading(_ p:Param,_ reading:Reading)->Reading {
        guard experience.relativePressure,["TurboPress","TurboInstr","IntakeAirPress","IntakeAirPressInstr","0B"].contains(p.label),let raw=reading.value else{return reading}
        var source=reading;var absolute=raw
        let manifold=p.label=="TurboPress" ? "IntakeAirPress":p.label=="TurboInstr" ? "IntakeAirPressInstr":""
        if !manifold.isEmpty,let param=params.first(where:{$0.label==manifold}),let r=readings[manifold],r.fresh,let v=r.value{source=r;absolute=Units.convert(v,unit:param.unit,celsius:true,km:true,pressure:p.unit).0}
        guard let atm=params.first(where:{["AtmosphPress","33"].contains($0.label)}),let r=readings[atm.label],r.fresh,abs(source.at.timeIntervalSince(r.at))<15,let v=r.value else{return reading}
        source.value=absolute-Units.convert(v,unit:atm.unit,celsius:true,km:true,pressure:p.unit).0
        return source
    }
    func unifiedAdvance()->Reading? {
        let channels=params.filter{$0.label.range(of:"^Cyl\\.[0-9]+AdvCorr$",options:.regularExpression) != nil}
        let values=channels.compactMap{fresh($0.label)};guard !channels.isEmpty,values.count==channels.count,values.allSatisfy({$0.value != nil}) else{return nil}
        let positives=values.filter{($0.value ?? 0)>0};let value=(positives.isEmpty ? values.min{($0.value ?? 0)<($1.value ?? 0)}:positives.max{($0.value ?? 0)<($1.value ?? 0)})?.value
        return Reading(value:value,display:value.map{number($0,0)} ?? "—",at:values.map{$0.at}.min() ?? Date())
    }
    func clusterItems(_ wide:Bool)->[CanvasItem] {
        experience.canvas[profile.name+(wide ? ":landscape":":portrait")] ?? meters().enumerated().map{i,meter in CanvasItem(id:"default-\(wide)-\(i)",key:meter.key,x:wide ? (Double(i)+0.5)/3: i==0 ? 0.5:i==1 ? 0.25:0.75,y:wide ? 0.42:i==0 ? 0.26:0.72,size:wide ? 0.30:i==0 ? 0.70:0.45)}
    }
    func setCluster(_ items:[CanvasItem],_ wide:Bool){experience.canvas[profile.name+(wide ? ":landscape":":portrait")]=items;save()}
}
struct AdaptiveDock:View {
    @EnvironmentObject var m:Dashboard
    @Binding var selection:Int;var settings:()->Void;var preview=false
    var ids:[Int]{var ids=m.experience.shortcuts.filter{(0...4).contains($0)};if m.experience.dockStyle=="ColorOS"{ids.removeAll{$0==0}};return ids}
    var body:some View {
        HStack(spacing:8){
            if m.experience.dockStyle=="ColorOS"{group([0])}
            if !ids.isEmpty{group(ids)}
            Button(action:settings){
                Image(systemName:"gearshape.fill").font(.title3)
                    .frame(width:44,height:44)
                    .modifier(DockSurface())
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("Configurações")
                .accessibilityIdentifier("dock-settings")
        }.padding(.horizontal,8).padding(.vertical,5).frame(maxWidth:.infinity).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
    func group(_ ids:[Int])->some View {
        HStack(spacing:2){ForEach(ids,id:\.self){id in let item=DockDestination.all[id]
            Button{if preview{selection=id}else{m.activePage=id;selection=id}}label:{VStack(spacing:3){Image(systemName:item.icon).foregroundStyle(selection==id ? Color(hex:m.prefs.accent).readableForeground:Color.primary).font(.system(size:19,weight:.semibold)).frame(width:34,height:27).background(selection==id ? Color(hex:m.prefs.accent):.clear,in:Circle());if m.experience.showLabels{Text(item.title).font(.system(size:10,weight:selection==id ? .bold:.regular)).lineLimit(1).minimumScaleFactor(0.65)}}.foregroundStyle(selection==id ? Color.primary:Color.secondary).frame(width:m.experience.showLabels ? 46:38,height:44)}.buttonStyle(.plain).highPriorityGesture(LongPressGesture(minimumDuration:0.6).onEnded{_ in if id==4 && !preview{m.prefs.recording.toggle();m.save()}},including:id==4 && !preview ? .all:.none).accessibilityLabel(item.title).accessibilityIdentifier("dock-\(id)")
        }}.padding(3).modifier(DockSurface())
    }
}
struct DockSurface:ViewModifier {
    @EnvironmentObject var m:Dashboard
    func body(content:Content)->some View {if m.experience.reducedEffects || m.experience.dockStyle=="Clássica"{content.background(Color(uiColor:.secondarySystemBackground),in:Capsule())}else{content.modifier(GlassControl())}}
}
struct DockSettingsView:View {
    @EnvironmentObject var m:Dashboard;@State private var selected=0
    @AppStorage("fd.hideHeader") private var hideHeader=false
    @AppStorage("fd.hideStatus") private var hideStatus=false
    @AppStorage("fd.hideDock") private var hideDock=false
    var body:some View{Form{
        Section("Tela cheia · Painel e Cluster"){
            Toggle("Ocultar cabeçalho",isOn:$hideHeader)
            Toggle("Ocultar barra de status do iPhone",isOn:$hideStatus)
            Toggle("Ocultar dock",isOn:$hideDock)
            Text("Use o botão de tela cheia no cabeçalho ou toque uma vez no Painel ou Cluster. O botão Mostrar barras restaura a navegação.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Prévia"){AdaptiveDock(selection:$selected,settings:{},preview:true).environmentObject(m).padding(.vertical,8)}
        Section("Aparência"){Picker("Estilo",selection:$m.experience.dockStyle){ForEach(["Fotos","Expressive","Clássica","ColorOS"],id:\.self){Text($0)}};Toggle("Mostrar nomes",isOn:$m.experience.showLabels);Text("A dock diminui quando você remove um atalho. Na ColorOS, Painel e Configurações ficam separados.").font(.caption).foregroundStyle(.secondary)}
        Section("Atalhos · arraste para ordenar") {ForEach(m.experience.shortcuts,id:\.self){id in if (0...4).contains(id){Label(DockDestination.all[id].title,systemImage:DockDestination.all[id].icon)}}.onMove{from,to in m.experience.shortcuts.move(fromOffsets:from,toOffset:to)}.onDelete{indices in m.experience.shortcuts.remove(atOffsets:indices)}
            ForEach(DockDestination.all.filter{!m.experience.shortcuts.contains($0.id)}){item in Button{m.experience.shortcuts.append(item.id)}label:{Label("Adicionar "+item.title,systemImage:"plus")}}
        }
        Section("Fundo"){PhotosPicker(selection:Binding(get:{nil as PhotosPickerItem?},set:{item in Task{if let data=try? await item?.loadTransferable(type:Data.self){try? data.write(to:Store.url("background.jpg"),options:.atomic);m.objectWillChange.send()}}}),matching:.images){Label("Escolher fotografia",systemImage:"photo")};Slider(value:$m.experience.dim,in:0.3...1){Text("Escurecimento")};Button("Remover fotografia",role:.destructive){try? FileManager.default.removeItem(at:Store.url("background.jpg"));m.objectWillChange.send()}}
    }.navigationTitle("Temas e navegação").toolbar{EditButton()}.onDisappear{m.save()}}
}
struct ConnectionDetailView:View {
    @EnvironmentObject var m:Dashboard
    var body:some View{List{
        Section(m.connectionStage){Text(m.status);LabeledContent("Transporte",value:m.prefs.transport);LabeledContent("Perfil",value:m.profile.name);LabeledContent("Últimos dados",value:m.readings.values.map{$0.at}.max()?.formatted() ?? "Nenhuma leitura")}
        Section("Onde verificar"){Label("1. Adaptador",systemImage:"antenna.radiowaves.left.and.right");Text(m.connecting ? "Aguardando conexão ou resposta. Abra o registro para identificar a etapa.":m.connected ? "O transporte está aberto e houve resposta do adaptador.":"Wi-Fi: conecte à rede do scanner e permita Rede Local. BLE: ligue o Bluetooth e selecione um modelo compatível.");Label("2. Central",systemImage:"cpu");Text("Mantenha a ignição ligada. OBD-II oferece apenas sensores padronizados anunciados pelo carro. Para os parâmetros específicos PSA, selecione AUTO ou o perfil exato da ECU em Configurações.");Text("Somente tensão não comprova a comunicação completa com o motor.").font(.caption)}
        Section{if m.connected || m.connecting{Button("Desconectar",role:.destructive){m.disconnect()}}else{Button("Tentar novamente"){m.connect()}};NavigationLink("Configurar conexão"){SettingsView()};NavigationLink("Ver / exportar registro"){CommunicationView()}}
    }.navigationTitle("Diagnóstico da conexão")}
}
struct FunctionsGuideView:View {
    @EnvironmentObject var m:Dashboard
    var body:some View{List{Section("Primeira conexão"){Text("1. Ligue a ignição e conecte o adaptador à tomada OBD do veículo.\n2. Conecte o iPhone por Wi-Fi ou Bluetooth LE compatível.\n3. Em Configurações, escolha o transporte e o perfil da central.\n4. Toque no estado da conexão para acompanhar cada etapa.")};ForEach(DockDestination.all){item in Section{Label(item.title,systemImage:item.icon).font(.headline);Text(item.explanation)}};Section("Configurações"){Text("Use a engrenagem para trocar a central, os parâmetros, as unidades, o tema, a dock e os alertas. Os ajustes visuais não mudam os dados originais gravados.")};Section("Entenda as leituras"){Text("Um traço indica ausência de leitura. Após desconectar, os últimos números ficam na tela com data e indicação de histórico. Uma faixa de manômetro é visual e não representa um limite de diagnóstico validado para a ECU.")}}.navigationTitle("Guia de funções")}
}
struct IntroductionView:View {
    @EnvironmentObject var m:Dashboard;@Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dismiss) private var dismiss;@State private var page=0;@State private var animate=false
    var body:some View{VStack(spacing:20){
        HStack{Text("Bem-vindo ao FrenchDiag").font(.title2.bold());Spacer();Button("Pular"){finish()}}.padding()
        TabView(selection:$page){ForEach(0..<7,id:\.self){index in ScrollView{VStack(spacing:24){Image(systemName:index==0 ? "car.side.waves.up.fill":index==6 ? "gearshape.fill":DockDestination.all[index-1].icon).font(.system(size:76)).foregroundStyle(Color(hex:m.prefs.accent)).scaleEffect(animate && !reducedMotion && !m.experience.reducedEffects ? 1.05:1).padding(30);Text(index==0 ? "Seu primeiro diagnóstico":index==6 ? "Deixe do seu jeito":DockDestination.all[index-1].title).font(.largeTitle.bold());Text(index==0 ? "Comece com a ignição ligada e um scanner compatível com o iPhone. Selecione Wi-Fi ou BLE e o perfil correto em Configurações. Toque no estado da conexão para resolver problemas.":index==6 ? "Personalize cores e atalhos, ajuste os sensores e escolha efeitos mais leves. O guia fica sempre disponível nas Configurações. Valores e limites dependem da central, do veículo e do adaptador.":DockDestination.all[index-1].explanation).font(.title3).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)}.padding(28)}.tag(index)}}.tabViewStyle(.page)
        Button(page==6 ? "Começar":"Próximo"){if page==6{finish()}else{withAnimation(reducedMotion || m.experience.reducedEffects ? nil:.easeInOut){page+=1}}}.buttonStyle(.borderedProminent).controlSize(.large).padding(.bottom,24)
    }.onAppear{if !reducedMotion && !m.experience.reducedEffects{withAnimation(.easeInOut(duration:1.5).repeatForever(autoreverses:true)){animate=true}}}}
    func finish(){m.experience.introductionSeen=true;m.save();dismiss()}
}
struct RecordingCard:View {
    @EnvironmentObject var m:Dashboard
    var body:some View{VStack(alignment:.leading,spacing:14){
        Label(m.prefs.recording ? m.connected ? "Gravação CSV em andamento":"Gravação aguardando conexão":"Gravação CSV pausada",systemImage:m.prefs.recording && m.connected ? "record.circle.fill":"pause.circle").font(.headline)
        HStack{Label("\(m.samples) amostras",systemImage:"chart.xyaxis.line");Spacer();Text(Duration.seconds(m.recordingSeconds).formatted(.time(pattern:.hourMinuteSecond))).monospacedDigit()}.font(.subheadline)
        HStack{Button{m.prefs.recording.toggle();m.save()}label:{Label(m.prefs.recording ? "Pausar":"Gravar",systemImage:m.prefs.recording ? "pause.fill":"record.circle")}.buttonStyle(.borderedProminent);Button("Marcar evento"){m.markRecordingEvent()}.buttonStyle(.bordered).disabled(!m.prefs.recording || !m.connected)}
        Toggle("Gravar todos os parâmetros",isOn:$m.experience.recordAll)
        Text("Inclui os parâmetros da central ativa, mesmo fora da tela. Consultas extras podem reduzir a frequência. O CSV preserva o horário, a idade e a qualidade de cada leitura.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        Picker("Intervalo de gravação",selection:$m.prefs.interval){Text("0,5 s").tag(0.5);Text("1 s").tag(1.0);Text("2 s").tag(2.0)}.pickerStyle(.segmented)
    }.padding(.vertical,8).onChange(of:m.prefs.recording){_,_ in m.save()}.onChange(of:m.experience.recordAll){_,_ in m.save()}.onChange(of:m.prefs.interval){_,_ in m.save()}}
}
struct ComparisonView:View {
    @EnvironmentObject var m:Dashboard;@State private var selected=0
    let pairs=[("Turbo","TurboInstr","TurboPress"),("Combustível","FuelPressInstr","FuelPress"),("Comando de admissão","InCamDephaserInstr","InCamDephaser"),("Comando de escape","ExCamDephaserInstr","ExCamDephaser")]
    var pair:(String,String,String){pairs[selected]}
    var available:Bool{m.params.contains{$0.label==pair.1} && m.params.contains{$0.label==pair.2}}
    var body:some View{List{Picker("Comparar",selection:$selected){ForEach(pairs.indices,id:\.self){i in Text(pairs[i].0).tag(i)}};if available{Chart{ForEach([pair.1,pair.2],id:\.self){key in ForEach(Array((m.series[key] ?? []).enumerated()),id:\.offset){_,p in if let value=p.value{LineMark(x:.value("Hora",p.at),y:.value("Valor",value)).foregroundStyle(by:.value("Leitura",key==pair.1 ? "Solicitado":"Medido"))}}}}.frame(height:280);Text("Valores originais da ECU, na mesma unidade. As aquisições são sequenciais e podem ter horários diferentes.").font(.caption)}else{ContentUnavailableView("Par não disponível",systemImage:"chart.xyaxis.line",description:Text("Este perfil não oferece os dois sensores necessários."))}}.navigationTitle("Solicitado × medido").onAppear{m.prefs.graphs=[pair.1,pair.2]}.onChange(of:selected){_,_ in m.prefs.graphs=[pair.1,pair.2]}}
}
extension Dashboard {
    func markRecordingEvent(){
        guard connected,prefs.recording,recordStarted != nil,let current=sessions.first else{return}
        do{let at=Date();let millis=String(Int64(at.timeIntervalSince1970*1000));let text=Store.csv([millis,"event",profile.name,"__event__","","","Evento manual",millis,"","0","event"]);let file=try FileHandle(forWritingTo:Store.url(current.filename));defer{try? file.close()};try file.seekToEnd();try file.write(contentsOf:Data(text.utf8));message="Evento marcado em "+at.formatted()}catch{self.error=error.localizedDescription}
    }
}

extension Color {
    var readableForeground:Color {let c=UIColor(self);var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0;c.getRed(&r,green:&g,blue:&b,alpha:&a);return r*0.299+g*0.587+b*0.114>0.55 ? .black:.white}
}
