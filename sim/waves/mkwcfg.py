# AI-assisted helper: writes a Vivado xsim .wcfg (wave list, radix, zoom window) for report figures.
import json, sys
RADIX = {"dec": "SIGNEDDECRADIX", "unsigned": "UNSIGNEDDECRADIX", "bin": "BINARYRADIX", "hex": "HEXRADIX", "": None}
def ps(t): return "{:,} ps".format(int(t))
def build(spec):
    o = ['<?xml version="1.0" encoding="UTF-8"?>', '<wave_config>', '   <wave_state>', '   </wave_state>',
         '   <db_ref_list>', f'      <db_ref path="{spec["wdb"]}" id="1">', '         <top_modules>']
    o += [f'            <top_module name="{m}" />' for m in spec["tops"]]
    o += ['         </top_modules>', '      </db_ref>', '   </db_ref_list>', '   <zoom_setting>',
          f'      <ZoomStartTime time="{ps(spec["t0"])}"></ZoomStartTime>',
          f'      <ZoomEndTime time="{ps(spec["t1"])}"></ZoomEndTime>',
          f'      <Cursor1Time time="{ps(spec.get("cursor", spec["t0"]))}"></Cursor1Time>', '   </zoom_setting>',
          '   <column_width_setting>', f'      <NameColumnWidth column_width="{spec.get("namew", 300)}"></NameColumnWidth>',
          f'      <ValueColumnWidth column_width="{spec.get("valw", 160)}"></ValueColumnWidth>', '   </column_width_setting>',
          '   <WVObjectSize size="%d" />' % len(spec["waves"])]
    for i, w in enumerate(spec["waves"]):
        if w[0] == "div":
            o += [f'   <wvobject type="divider" fp_name="divider{i}">', f'      <obj_property name="label">{w[1]}</obj_property>',
                  '      <obj_property name="DisplayName">label</obj_property>', '   </wvobject>']
            continue
        path, kind, rad = w[0], w[1], w[2]
        name = path.split("/")[-1] + (w[3] if len(w) > 3 else "")
        o += [f'   <wvobject fp_name="{path}" type="{kind}">', f'      <obj_property name="ElementShortName">{name}</obj_property>',
              f'      <obj_property name="ObjectShortName">{name}</obj_property>']
        if RADIX.get(rad): o.append(f'      <obj_property name="Radix">{RADIX[rad]}</obj_property>')
        if len(w) > 4 and w[4] == "analog":
            o += ['      <obj_property name="WaveformStyle">STYLE_ANALOG</obj_property>',
                  '      <obj_property name="CellHeight">110</obj_property>',
                  '      <obj_property name="AnalogInterpolation">ANALOG_INTERPOLATION_LINEAR</obj_property>']
        o.append('   </wvobject>')
    o.append('</wave_config>')
    return "\n".join(o) + "\n"
spec = json.load(open(sys.argv[1]))
for fig in spec["figs"]:
    s = dict(spec); s.update(fig)
    open(fig["out"], "w").write(build(s))
    print("wrote", fig["out"])
