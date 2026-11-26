import SwiftUI

struct ClusterCanvasView:View {
    @EnvironmentObject var m:Dashboard
    @State private var editing=false;@State private var undo:[[CanvasItem]]=[];@State private var selection:String?
    @State private var dragOrigin:CanvasItem?;@State private var picker=false
    var body:some View{GeometryReader{g in let wide=g.size.width>g.size.height;let items=m.clusterItems(wide);let height=max(420,g.size.height-60)
        VStack(spacing:6){HStack{Button(editing ? "Concluir":"Editar"){editing.toggle()};if editing{Button{if let old=undo.popLast(){m.setCluster(old,wide)}}label:{Label("Desfazer",systemImage:"arrow.uturn.backward")}.disabled(undo.isEmpty);Button{picker=true}label:{Image(systemName:"plus")};Menu("Restaurar"){Button("Somente posições"){remember(items);var copy=items;for i in copy.indices{copy[i].x=Double(i%2)*0.5+0.25;copy[i].y=Double(i/2)*0.3+0.2};m.setCluster(copy,wide)};Button("Somente tamanhos"){remember(items);m.setCluster(items.map{var item=$0;item.size=0.44;return item},wide)};Button("Somente aparência"){remember(items);m.setCluster(items.map{var item=$0;item.kind="dial";return item},wide)}};Spacer();Text(wide ? "Paisagem":"Retrato").font(.caption)}.padding(.horizontal)
            ScrollView{ZStack(alignment:.topLeading){
                if editing{Canvas{context,size in var path=Path();for x in stride(from:0.0,through:size.width,by:20){path.move(to:CGPoint(x:x,y:0));path.addLine(to:CGPoint(x:x,y:size.height))};for y in stride(from:0.0,through:size.height,by:20){path.move(to:CGPoint(x:0,y:y));path.addLine(to:CGPoint(x:size.width,y:y))};context.stroke(path,with:.color(.gray.opacity(0.25)),lineWidth:0.5)}}
                ForEach(items){item in element(item).frame(width:g.size.width*item.size,height:g.size.width*item.size).overlay{if editing{RoundedRectangle(cornerRadius:12).stroke(selection==item.id ? Color(hex:m.prefs.accent):.gray,lineWidth:1)}}.position(x:item.x*g.size.width,y:item.y*height).gesture(DragGesture().onChanged{value in guard editing else{return};if dragOrigin==nil{dragOrigin=item;remember(items)};selection=item.id;guard let origin=dragOrigin,origin.id==item.id else{return};var copy=m.clusterItems(wide);if let i=copy.firstIndex(where:{$0.id==item.id}){let half=g.size.width*item.size/2;let rawX=origin.x*g.size.width+value.translation.width;let rawY=origin.y*height+value.translation.height;copy[i].x=min(g.size.width-half,max(half,(rawX/20).rounded()*20))/g.size.width;copy[i].y=min(height-half,max(half,(rawY/20).rounded()*20))/height;m.setCluster(copy,wide)}}.onEnded{_ in dragOrigin=nil})
                    .onTapGesture{if editing{selection=item.id}}.contextMenu{Button("Remover",role:.destructive){remember(items);m.setCluster(items.filter{$0.id != item.id},wide)}}
                }
            }.frame(height:height)}
            if editing,let id=selection,let index=items.firstIndex(where:{$0.id==id}){Slider(value:Binding(get:{m.clusterItems(wide).first{$0.id==id}?.size ?? 0.4},set:{size in var copy=m.clusterItems(wide);if let i=copy.firstIndex(where:{$0.id==id}){copy[i].size=size;m.setCluster(copy,wide)}}),in:0.18...0.9,onEditingChanged:{started in if started{remember(items)}}).accessibilityLabel("Tamanho do elemento");Text(items[index].key).font(.caption)}
        }.sheet(isPresented:$picker){NavigationStack{List{ForEach(m.params.filter{$0.numeric}){p in Menu(p.title){ForEach(["dial","digital","minmax"],id:\.self){kind in Button(kind=="dial" ? "Manômetro":kind=="digital" ? "Valor digital":"Mínimo / máximo"){remember(items);var copy=items;copy.append(CanvasItem(key:p.label,kind:kind,x:0.5,y:0.5,size:0.4));m.setCluster(copy,wide);picker=false}}}};Button("Correção de avanço unificada"){remember(items);var copy=items;copy.append(CanvasItem(key:"__advance_correction__",kind:"digital",x:0.5,y:0.5,size:0.4));m.setCluster(copy,wide);picker=false}}.navigationTitle("Adicionar elemento").toolbar{Button("Concluir"){picker=false}}}}
    }.onChange(of:m.profile.name){_,_ in undo=[];selection=nil}}
    func remember(_ items:[CanvasItem]){undo.append(items);undo=Array(undo.suffix(30))}
    @ViewBuilder func element(_ item:CanvasItem)->some View {
        if item.key=="__advance_correction__"{VStack{Text("Correção de avanço").font(.caption);Text(m.unifiedAdvance()?.display ?? "—").font(.largeTitle.bold());Text("°").font(.caption)}}
        else if let p=m.params.first(where:{$0.label==item.key}){
            if item.kind=="minmax"{VStack{Text(p.title).font(.caption);Text(m.extrema[item.key].map{"↓ "+number($0.0)+"  ↑ "+number($0.1)} ?? "—").monospacedDigit()}}
            else if item.kind=="digital"{VStack{Text(p.title).font(.caption);Text(m.display(p,m.readings[p.label]).0).font(.largeTitle.bold()).minimumScaleFactor(0.3);Text(m.display(p,m.readings[p.label]).1).font(.caption)}}
            else{DialView(meter:m.meters().first{$0.key==item.key} ?? Meter(key:item.key,maximum:Double(max(p.limit,1))))}
        }
    }
}
enum SensorExplanation {
    static func text(_ p:Param)->String {
        let name=p.label.lowercased()
        if ["revs","0c"].contains(name){return "Mede a rotação do motor em rpm. A leitura varia com aceleração e carga; em marcha lenta pode oscilar com ar-condicionado e outros consumidores. Compare em condições equivalentes."}
        if name.contains("dephaser"){return "Acompanha o comando variável de válvulas. Solicitado é a posição desejada pela ECU; medido é a posição informada pelo sensor. Compare as curvas sob a mesma condição. Diferenças momentâneas não confirmam defeito."}
        if name.contains("press") || name=="0b"{return "Mede pressão no circuito indicado. Solicitado é o objetivo da ECU; medido é o retorno do sensor. A unidade original é \(p.unit). Pressão absoluta inclui a atmosfera; pressão relativa desconta a atmosfera quando medida. Valores variam com carga, altitude e temperatura."}
        if name.contains("temp") || ["05","0f","coolant"].contains(name){return "Mede temperatura no ponto indicado, em \(p.unit). A leitura muda com aquecimento, carga e ventilação. A temperatura externa, do ar admitido e do líquido não são equivalentes."}
        if name.contains("advcorr"){return "Mostra a correção de avanço deste cilindro, em \(p.unit). O sinal e a estratégia dependem da ECU; interprete junto à carga e rotação. O valor unificado prioriza o maior positivo; sem positivos, usa o mais negativo."}
        return p.description+"\nUnidade: "+(p.unit.isEmpty ? "Estado / sem unidade":p.unit)+". Compare variações em condições semelhantes e consulte o procedimento específico da central. Faixas de referência não são exibidas sem validação para esta ECU."
    }
}
