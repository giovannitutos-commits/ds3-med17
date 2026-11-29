import SwiftUI

@main struct FrenchDiagApp:App {
    @StateObject private var model=Dashboard()
    @Environment(\.scenePhase) private var phase
    var body:some Scene {WindowGroup {RootView().environmentObject(model).preferredColorScheme(model.prefs.theme=="Sistema" ? nil:model.prefs.theme=="Claro" ? .light:.dark).tint(Color(hex:model.prefs.accent)).onChange(of:phase){_,p in if p == .active{model.enterForeground()}else if p == .background{model.enterBackground()}}}}
}
extension Color {
    init(hex:String){let text=hex.replacingOccurrences(of:"#",with:"");let n=UInt32(text,radix:16) ?? 0xBFF078;self.init(.sRGB,red:Double((n>>16)&255)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255,opacity:1)}
    var hexValue:String {let c=UIColor(self);var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0;c.getRed(&r,green:&g,blue:&b,alpha:&a);return String(format:"#%02X%02X%02X",Int(r*255),Int(g*255),Int(b*255))}
}
struct GlassControl:ViewModifier {
    func body(content:Content)->some View {if #available(iOS 26.0,*) {content.glassEffect(.regular,in:.capsule)}else{content.background(.ultraThinMaterial,in:Capsule())}}
}
struct RootView:View {
    @EnvironmentObject var m:Dashboard
    @State private var settings=false;@State private var intro=false;@State private var connection=false
    @State private var immersive=false
    @State private var editPanel=false
    @AppStorage("fd.hideHeader") private var hideHeader=false
    @AppStorage("fd.hideStatus") private var hideStatus=false
    @AppStorage("fd.hideDock") private var hideDock=false
    private var dashboardPage:Bool { m.activePage == 0 || m.activePage == 1 }
    private var headerHidden:Bool { dashboardPage && (hideHeader || immersive) }
    private var dockHidden:Bool { dashboardPage && (hideDock || immersive) }
    private var statusHidden:Bool { dashboardPage && (hideStatus || immersive) }
    private func toggleImmersive(){if immersive || headerHidden || dockHidden || statusHidden{restoreChrome()}else{immersive=true}}
    private func restoreChrome(){immersive=false;hideHeader=false;hideStatus=false;hideDock=false}
    private var identity:some View {
        VStack(alignment:.leading,spacing:1){
            Text("FrenchDiag").font(.system(size:17,weight:.bold)).fixedSize(horizontal:true,vertical:false)
            Text(m.profile.name).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal:false,vertical:true)
        }.layoutPriority(3)
    }
    private var connectionBadge:some View {
        Button{connection=true}label:{
            HStack(spacing:4){Circle().fill(m.connected ? .green:m.connecting ? .orange:.gray).frame(width:6,height:6)
                Text(m.connected ? "Conectado":m.connecting ? "Conectando":"Desconectado").font(.system(size:10,weight:.medium)).fixedSize()
            }.padding(.horizontal,7).frame(height:28).background(.thinMaterial,in:Capsule()).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Estado da conexão")
    }
    private var headerActions:some View {
        HStack(spacing:0){
            headerButton(m.prefs.recording ? "record.circle.fill":"record.circle",label:m.prefs.recording ? "Pausar gravação":"Iniciar gravação",color:m.prefs.recording ? .red:.primary){m.prefs.recording.toggle();m.save()}
            if !m.faults.isEmpty{headerButton("exclamationmark.triangle.fill",label:"Falhas detectadas",color:.orange){m.activePage=2}}
            if m.activePage==0{headerButton("slider.horizontal.3",label:"Personalizar painel",color:Color(hex:m.prefs.accent)){editPanel=true}}
            if dashboardPage{headerButton("arrow.up.left.and.arrow.down.right",label:"Tela cheia",color:.primary){toggleImmersive()}}
        }.padding(.horizontal,2).background(.thinMaterial,in:Capsule())
    }
    private func compactHeader(width:CGFloat)->some View {
        Group {
            if width >= (m.faults.isEmpty ? 340:380) {
                HStack(spacing:6){
                    identity
                    Spacer(minLength:2)
                    connectionBadge
                    headerActions
                }.frame(maxWidth:.infinity,alignment:.leading)
            } else {
                VStack(alignment:.leading,spacing:3){
                    identity.frame(maxWidth:.infinity,alignment:.leading)
                    HStack(spacing:6){connectionBadge;Spacer(minLength:2);headerActions}
                        .frame(maxWidth:.infinity)
                }
            }
        }.padding(.horizontal,8).padding(.vertical,3)
            .frame(width:width,alignment:.leading)
    }
    private func headerButton(_ icon:String,label:String,color:Color,action:@escaping ()->Void)->some View {
        Button(action:action){Image(systemName:icon).font(.system(size:15,weight:.semibold)).foregroundStyle(color).frame(width:30,height:40).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(label)
    }
    var body:some View {
        ZStack {
            if let image=UIImage(contentsOfFile:Store.url("background.jpg").path){Image(uiImage:image).resizable().scaledToFill().ignoresSafeArea().overlay(Color.black.opacity(m.experience.dim)).allowsHitTesting(false)}
            NavigationStack {
                GeometryReader{geometry in
                VStack(spacing:0) {
                    if !headerHidden{compactHeader(width:geometry.size.width)}
                    Group {switch m.activePage {
                    case 1:ClusterCanvasView(chromeHidden:headerHidden,onTapControls:toggleImmersive)
                    case 2:DiagnosticHomeView()
                    case 3:WorkshopHomeView()
                    case 4:HistoryView()
                    default:PanelView(edit:$editPanel,onBlankTap:toggleImmersive)
                    }}.frame(maxWidth:.infinity,maxHeight:.infinity)
                    if !dockHidden {
                        AdaptiveDock(selection:$m.activePage,settings:{settings=true})
                    }
                    if headerHidden || dockHidden || statusHidden {
                        HStack {
                            Spacer()
                            Button(action:restoreChrome) {
                                Image(systemName:"arrow.down.right.and.arrow.up.left")
                                    .font(.system(size:16,weight:.semibold))
                                    .frame(width:48,height:48)
                                    .background(Color(uiColor:.secondarySystemBackground),in:Circle())
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Mostrar barras")
                            .accessibilityIdentifier("restore-chrome")
                        }.padding(.horizontal,8)
                    }
                }
                .frame(width:geometry.size.width,height:geometry.size.height,alignment:.topLeading)
                }
                .navigationTitle(DockDestination.all[min(4,max(0,m.activePage))].title).navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden,for:.navigationBar)
                .statusBarHidden(statusHidden)
            }
        }
        .sheet(isPresented:$settings){NavigationStack{SettingsView().toolbar{ToolbarItem(placement:.confirmationAction){Button("Concluir"){m.save();settings=false}}}}}
        .sheet(isPresented:$connection){NavigationStack{ConnectionDetailView().toolbar{Button("Concluir"){connection=false}}}}
        .sheet(isPresented:$m.showBLEPicker){NavigationStack{BLEDevicesView(connectOnSelection:true).toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancelar"){m.showBLEPicker=false}}}}}
        .fullScreenCover(isPresented:$intro){IntroductionView()}
        .background(ShareBridge(url:m.share){m.share=nil}.frame(width:0,height:0))
        .alert(m.error == nil ? "Resultado":"FrenchDiag",isPresented:Binding(get:{m.error != nil || m.message != nil},set:{if !$0{m.error=nil;m.message=nil}})){Button("OK"){m.error=nil;m.message=nil}}message:{Text(m.error ?? m.message ?? "")}
        .task{intro = !m.experience.introductionSeen && !ProcessInfo.processInfo.arguments.contains("-ui-testing");m.autoConnect()}
    }
}
struct DiagnosticHomeView:View {
    var body:some View{List{NavigationLink{FaultsView().toolbar(.visible,for:.navigationBar)}label:{Label("Códigos de falha · DTC",systemImage:"checklist")};NavigationLink{MotorView().toolbar(.visible,for:.navigationBar)}label:{Label("Sensores e central",systemImage:"engine.combustion")};NavigationLink{GraphsView().toolbar(.visible,for:.navigationBar)}label:{Label("Gráficos ao vivo",systemImage:"chart.xyaxis.line")};NavigationLink{ComparisonView().toolbar(.visible,for:.navigationBar)}label:{Label("Comparar solicitado × medido",systemImage:"waveform.path")};NavigationLink{ModulesView().toolbar(.visible,for:.navigationBar)}label:{Label("Centrais secundárias",systemImage:"cpu")};NavigationLink{TPMSView().toolbar(.visible,for:.navigationBar)}label:{Label("Pressão dos pneus",systemImage:"car.side")}}}
}
struct WorkshopHomeView:View {
    var body:some View{List{NavigationLink{WorkshopView().toolbar(.visible,for:.navigationBar)}label:{Label("Relatório antes / depois",systemImage:"doc.text.magnifyingglass")};NavigationLink{MotorView().toolbar(.visible,for:.navigationBar)}label:{Label("Procedimentos e testes",systemImage:"wrench.and.screwdriver")};NavigationLink{TripsView().toolbar(.visible,for:.navigationBar)}label:{Label("Viagens, mapa e consumo",systemImage:"map")};NavigationLink{CommunicationView().toolbar(.visible,for:.navigationBar)}label:{Label("Registro de comunicação",systemImage:"terminal")}}}
}
struct TPMSView:View {
    @EnvironmentObject var m:Dashboard
    var body:some View{List{Toggle("Consultar TPMS nesta tela",isOn:$m.prefs.tpms);Text("As consultas de pneus ficam pausadas ao sair desta tela para priorizar o motor.").font(.caption);ForEach(Catalog.tpms.usable){p in LabeledContent(p.title,value:m.display(p,m.readings[p.label]).0+" "+p.unit)};Text(m.tpmsNotice)}.navigationTitle("Pneus TPMS").onAppear{m.showTPMS=true}.onDisappear{m.showTPMS=false;m.save()}}
}
struct ShareSheet:UIViewControllerRepresentable {let url:URL;func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:[url],applicationActivities:nil)};func updateUIViewController(_ controller:UIActivityViewController,context:Context){}}
struct ShiftStrip:View {
    @EnvironmentObject var m:Dashboard
    var body:some View {VStack(spacing:7){HStack{Text("Shiftlight").font(.caption.bold());Spacer();Text(number(m.prefs.shiftTarget,0)+" rpm").font(.caption)};HStack(spacing:4){ForEach(0..<10){i in let threshold=m.prefs.shiftTarget-m.prefs.shiftLead+Double(i)*m.prefs.shiftLead/9;let lit=m.connected && (m.rpm?.value ?? -1)>=threshold;Capsule().fill((i<6 ? Color(hex:m.prefs.accent):i<8 ? .orange:.red).opacity(lit ? 1:0.15)).frame(height:7)}}}.padding(10).background(.thinMaterial,in:RoundedRectangle(cornerRadius:16)).accessibilityElement(children:.combine)}
}
struct SpanKey:LayoutValueKey {static let defaultValue=1}
struct SpanLayout:Layout {
    var columns:Int;var spacing:CGFloat=4
    func plan(_ proposal:ProposedViewSize,_ subviews:Subviews)->([CGRect],CGSize){
        let width=proposal.width ?? 360;let c=max(1,columns)
        let cell=max(1,(width-spacing*CGFloat(c-1))/CGFloat(c))
        var x=0;var y:CGFloat=0;var rowHeight:CGFloat=0;var rowStart=0;var frames:[CGRect]=[]
        func finishRow(){for index in rowStart..<frames.count{frames[index].size.height=rowHeight};y+=rowHeight+spacing;rowStart=frames.count;x=0;rowHeight=0}
        for view in subviews {
            let span=min(c,max(1,view[SpanKey.self]));if x+span>c && x>0{finishRow()}
            let w=cell*CGFloat(span)+spacing*CGFloat(span-1)
            let size=view.sizeThatFits(ProposedViewSize(width:w,height:nil))
            frames.append(CGRect(x:CGFloat(x)*(cell+spacing),y:y,width:w,height:size.height))
            rowHeight=max(rowHeight,size.height);x+=span;if x==c{finishRow()}
        }
        if rowStart<frames.count{finishRow()}
        return(frames,CGSize(width:width,height:max(0,y-spacing)))
    }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize{plan(proposal,subviews).1}
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()){let frames=plan(ProposedViewSize(width:bounds.width,height:nil),subviews).0;for (i,frame) in frames.enumerated(){subviews[i].place(at:CGPoint(x:bounds.minX+frame.minX,y:bounds.minY+frame.minY),proposal:ProposedViewSize(frame.size))}}
}
struct PanelView:View {
    @EnvironmentObject var m:Dashboard
    @Binding var edit:Bool
    var onBlankTap:()->Void
    var body:some View {GeometryReader{g in let landscape=g.size.width>g.size.height;let config=m.layout(landscape)
        ScrollView{VStack(spacing:config.dense ? 3:5){
            if m.connecting{ProgressView(m.status).padding()}
            if !m.connected,!m.readings.isEmpty{Label("Últimas leituras · "+(m.readings.values.map{$0.at}.max()?.formatted() ?? ""),systemImage:"clock.arrow.circlepath").font(.caption).foregroundStyle(.secondary).padding(8)}
            if !m.connected && !m.connecting {HStack{Text(m.status).font(.caption).foregroundStyle(.secondary);Spacer();Button("Conectar"){m.connect()}.buttonStyle(.bordered)}.padding(.vertical,4)}
            if m.prefs.shiftEnabled && config.shiftPosition==0{ShiftStrip()}
            SpanLayout(columns:config.columns,spacing:config.dense ? 3:8){
                ForEach(config.selected,id:\.self){key in if let p=m.params.first(where:{$0.label==key}){let tile=config.tiles[key] ?? Tile();ParameterTile(p:p,tile:tile,units:config.showUnits,shortLabels:config.shortLabels,landscape:landscape,dense:config.dense,onSingleTap:onBlankTap).layoutValue(key:SpanKey.self,value:tile.style=="card" ? tile.span:config.columns)}}
            }
            if m.prefs.shiftEnabled && config.shiftPosition>0{ShiftStrip()}
            if !m.tpmsNotice.isEmpty{Text(m.tpmsNotice).font(.caption).foregroundStyle(.orange).padding(6)}
        }.padding(.horizontal,config.dense ? 4:8).padding(.bottom,config.dense ? 4:12)
            .frame(minHeight:g.size.height,alignment:.top)
            .background{Color.primary.opacity(0.001).contentShape(Rectangle()).onTapGesture(perform:onBlankTap).accessibilityIdentifier("panel-blank")}
        }
        .sheet(isPresented:$edit){NavigationStack{PanelEditor(landscape:landscape).toolbar{ToolbarItem(placement:.confirmationAction){Button("Concluir"){edit=false}}}}}
    }}
}
struct ParameterTile:View {
    @EnvironmentObject var m:Dashboard
    @State private var detail=false
    @State private var customize=false
    let p:Param;let tile:Tile;let units:Bool;var shortLabels=true;var landscape=false;var dense=true;var onSingleTap:()->Void = {}
    var valueSize:Double{dense ? max(10,tile.fontSize*0.84):tile.fontSize}
    var body:some View {
        let data=m.display(p,m.readings[p.label]);let alarm=m.alarmOn(p)
        let accent=Color(hex:tile.color=="#BFF078" ? m.prefs.accent:tile.color)
        let stale=m.readings[p.label] != nil && m.fresh(p.label)==nil
        Group {
            if tile.style=="card" {
                VStack(alignment:.leading,spacing:dense ? 2:4){
                    Text(PanelLabel.title(p,short:shortLabels,span:tile.span))
                        .font(.system(size:max(8,valueSize-4))).foregroundStyle(.secondary)
                        .lineLimit(2).minimumScaleFactor(0.75)
                    Text(data.0+(units && !data.1.isEmpty ? " "+data.1:""))
                        .font(.system(size:valueSize,weight:.bold,design:.rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.45).foregroundStyle(accent)
                    extrema.font(.system(size:dense ? 7:9)).foregroundStyle(.secondary)
                    if stale{Image(systemName:"clock").font(.system(size:8)).foregroundStyle(.secondary).accessibilityLabel("Última leitura")}
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                    .padding(dense ? 3:6).frame(minHeight:dense ? 46:68)
            } else {
                VStack(spacing:dense ? 1:3){
                    HStack(spacing:4){
                        Text(p.title).font(.system(size:valueSize)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength:0)
                        extrema.font(.system(size:dense ? 7:9)).foregroundStyle(.secondary)
                        if stale{Image(systemName:"clock").font(.system(size:8)).foregroundStyle(.secondary).accessibilityLabel("Última leitura")}
                        Text(data.0+(units ? " "+data.1:"")).font(.system(size:valueSize,weight:.semibold)).monospacedDigit().foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.55).layoutPriority(1)
                    }
                    if tile.style=="bar"{GeometryReader{g in
                        let value=m.fresh(p.label)?.value
                        let ratio=value.map{min(1,max(0,($0-tile.minimum)/max(0.001,tile.maximum-tile.minimum)))} ?? 0
                        ZStack(alignment:.leading){Capsule().fill(.gray.opacity(0.2));Capsule().fill(accent).frame(width:g.size.width*ratio)}
                    }.frame(height:dense ? 3:4)}
                }.padding(.horizontal,dense ? 5:7).padding(.vertical,dense ? 3:7)
            }
        }.background(alarm ? Color.red.opacity(0.35):Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:dense ? 7:10))
            .overlay{RoundedRectangle(cornerRadius:dense ? 7:10).stroke(alarm ? .red:Color.primary.opacity(0.08),lineWidth:1)}
            .accessibilityElement(children:.combine)
            .contentShape(Rectangle())
            .gesture(TapGesture(count:2).exclusively(before:TapGesture()).onEnded{gesture in
                switch gesture{case .first:customize=true;case .second:onSingleTap()}
            })
            .accessibilityIdentifier("parameter-"+p.label)
            .accessibilityAction(named:Text("Personalizar parâmetro")){customize=true}
            .accessibilityAction(named:Text("Ver gráfico")){detail=true}
            .sheet(isPresented:$customize){NavigationStack{
                TileEditor(key:p.label,landscape:landscape).toolbar{ToolbarItem(placement:.confirmationAction){Button("Concluir"){customize=false}}}
            }}
            .sheet(isPresented:$detail){NavigationStack{ParameterDetail(p:p).toolbar{Button("Concluir"){detail=false}}}}
            .contextMenu{Button("Ajustar parâmetro"){customize=true};Button("Ver gráfico do sensor"){detail=true}}
    }
    @ViewBuilder var extrema:some View {if tile.showExtrema,let e=m.extrema[p.label]{Text("↓ \(number(e.0,0))  ↑ \(number(e.1,0)) \(p.unit) ECU").lineLimit(1).minimumScaleFactor(0.5)}}
}
struct MetersView:View {
    @EnvironmentObject var m:Dashboard
    @State private var edit=false;@State private var fullShift=false
    var body:some View {GeometryReader{g in let wide=g.size.width>g.size.height
        ScrollView{VStack(spacing:12){
            if m.prefs.shiftEnabled{ShiftStrip().onTapGesture{fullShift=true}}
            if wide{HStack(alignment:.center,spacing:8){ForEach(0..<3,id:\.self){i in DialView(meter:m.meters()[i]).frame(width:(g.size.width-40)/3)}}}
            else{DialView(meter:m.meters()[0]).frame(height:min(g.size.width-24,360));HStack(spacing:8){ForEach(1..<3,id:\.self){i in DialView(meter:m.meters()[i])}}.frame(height:(g.size.width-24)/2+35)}
            Button{edit=true}label:{Label("Personalizar",systemImage:"slider.horizontal.3").padding(.horizontal,16).padding(.vertical,10)}.modifier(GlassControl())
            Button("Shiftlight em tela cheia"){fullShift=true}.font(.caption)
        }.padding(12)}
    }.sheet(isPresented:$edit){NavigationStack{MeterEditor().toolbar{ToolbarItem(placement:.confirmationAction){Button("Concluir"){edit=false}}}}}
        .fullScreenCover(isPresented:$fullShift){FullShiftView{fullShift=false}}
    }
}
struct DialView:View {
    @EnvironmentObject var m:Dashboard;let meter:Meter
    func axis(_ raw:Double)->String {
        guard let p=m.params.first(where:{$0.label==meter.key}) else{return number(raw,0)}
        return m.display(p,Reading(value:raw,display:number(raw,0))).0
    }
    var body:some View {
        let p=m.params.first{$0.label==meter.key};let r=m.fresh(meter.key);let value=r?.value;let ratio=value.map{min(1,max(0,($0-meter.minimum)/max(0.001,meter.maximum-meter.minimum)))} ?? 0
        let band=(value.flatMap{v in meter.bands.last(where:{v >= $0.start})?.hex}) ?? meter.bands.first?.hex ?? m.prefs.accent
        VStack(spacing:0){Text(p?.title ?? meter.key).font(.headline).lineLimit(2).minimumScaleFactor(0.6);GeometryReader{g in let side=min(g.size.width,g.size.height);ZStack{
            Circle().trim(from:0,to:0.75).stroke(Color.gray.opacity(0.22),style:StrokeStyle(lineWidth:max(7,side*0.045),lineCap:.round)).rotationEffect(.degrees(135))
            if let v=value{Circle().trim(from:0,to:0.75*ratio).stroke(Color(hex:v>=meter.maximum ? meter.maxHex:band),style:StrokeStyle(lineWidth:max(7,side*0.045),lineCap:.round)).rotationEffect(.degrees(135))}
            VStack(spacing:3){Text(p.map{m.display($0,r).0} ?? "—").font(.system(size:max(24,side*0.19),weight:.bold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5);Text(p.map{m.display($0,r).1} ?? "").font(.system(size:max(12,side*0.065))).foregroundStyle(.secondary)}.padding(side*0.1)
        }.frame(width:side,height:side).frame(maxWidth:.infinity,maxHeight:.infinity)};HStack{Text(axis(meter.minimum));Spacer();Text(axis(meter.maximum))}.font(.caption2).foregroundStyle(.secondary).padding(.horizontal,12)}.padding(8)
    }
}
struct FullShiftView:View {
    @EnvironmentObject var m:Dashboard;let close:()->Void
    @State private var latched=false
    var background:Color{guard let rpm=m.rpm?.value else{return .black};if rpm>=m.prefs.shiftTarget || latched && rpm>=m.prefs.shiftTarget-100{return Color(hex:m.prefs.shiftMaxHex)};return Color(hex:m.prefs.shiftBands.sorted{$0.start<$1.start}.last(where:{rpm >= $0.start})?.hex ?? "#000000")}
    var body:some View {ZStack{background.ignoresSafeArea();VStack{HStack{Spacer();Button("Fechar",action:close).padding().modifier(GlassControl())};Spacer();Text(m.rpm?.value.map{number($0,0)} ?? "—").font(.system(size:110,weight:.bold,design:.rounded)).minimumScaleFactor(0.3).foregroundStyle(.white);Text("rpm").foregroundStyle(.white);ShiftStrip();Spacer()}.padding()}.onAppear{m.fullShiftVisible=true}.onDisappear{m.fullShiftVisible=false}.onChange(of:m.rpm?.value){_,rpm in latched=rpm.map{$0>=m.prefs.shiftTarget || latched && $0>=m.prefs.shiftTarget-100} ?? false}}
}

struct ShareBridge:UIViewControllerRepresentable {
    let url:URL?;let clear:()->Void
    class Coordinator {var showing:URL?}
    func makeCoordinator()->Coordinator{Coordinator()}
    func makeUIViewController(context:Context)->UIViewController{UIViewController()}
    func updateUIViewController(_ controller:UIViewController,context:Context){
        guard let url=url else{context.coordinator.showing=nil;return}
        guard context.coordinator.showing != url else{return}
        context.coordinator.showing=url
        DispatchQueue.main.async {
            guard var top=controller.view.window?.rootViewController else{context.coordinator.showing=nil;return}
            while let presented=top.presentedViewController{top=presented}
            guard !(top is UIActivityViewController) else{return}
            let activity=UIActivityViewController(activityItems:[url],applicationActivities:nil)
            activity.completionWithItemsHandler={_,_,_,_ in DispatchQueue.main.async{clear()}}
            activity.popoverPresentationController?.sourceView=top.view
            activity.popoverPresentationController?.sourceRect=CGRect(x:top.view.bounds.midX,y:top.view.bounds.midY,width:1,height:1)
            top.present(activity,animated:true)
        }
    }
}
