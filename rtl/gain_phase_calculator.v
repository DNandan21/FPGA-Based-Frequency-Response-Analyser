`timescale 1ns/1ps
// Fixed point power dB LUT, CORDIC phase, range and measured inter-channel skew correction.
module gain_phase_calculator(input clk,rst_n,start,input [9:0] peak_bin,
    input signed [34:0] t_re,t_im,f_re,f_im,input [70:0] t_power,f_power,input [79:0] t_total,f_total,
    input [2:0] gain_t,gain_f,input [31:0] period_ticks,skew_ticks,
    output reg busy,done,valid,output reg signed [31:0] gain_mdb,phase_mdeg,quality_mdb);
    function signed [31:0] lut;
        input [7:0] index;
        begin
            case(index)
                8'd0:lut=32'sd0;
                8'd1:lut=32'sd17;
                8'd2:lut=32'sd34;
                8'd3:lut=32'sd51;
                8'd4:lut=32'sd67;
                8'd5:lut=32'sd84;
                8'd6:lut=32'sd101;
                8'd7:lut=32'sd117;
                8'd8:lut=32'sd134;
                8'd9:lut=32'sd150;
                8'd10:lut=32'sd166;
                8'd11:lut=32'sd183;
                8'd12:lut=32'sd199;
                8'd13:lut=32'sd215;
                8'd14:lut=32'sd231;
                8'd15:lut=32'sd247;
                8'd16:lut=32'sd263;
                8'd17:lut=32'sd279;
                8'd18:lut=32'sd295;
                8'd19:lut=32'sd311;
                8'd20:lut=32'sd327;
                8'd21:lut=32'sd342;
                8'd22:lut=32'sd358;
                8'd23:lut=32'sd374;
                8'd24:lut=32'sd389;
                8'd25:lut=32'sd405;
                8'd26:lut=32'sd420;
                8'd27:lut=32'sd435;
                8'd28:lut=32'sd451;
                8'd29:lut=32'sd466;
                8'd30:lut=32'sd481;
                8'd31:lut=32'sd496;
                8'd32:lut=32'sd512;
                8'd33:lut=32'sd527;
                8'd34:lut=32'sd542;
                8'd35:lut=32'sd557;
                8'd36:lut=32'sd571;
                8'd37:lut=32'sd586;
                8'd38:lut=32'sd601;
                8'd39:lut=32'sd616;
                8'd40:lut=32'sd631;
                8'd41:lut=32'sd645;
                8'd42:lut=32'sd660;
                8'd43:lut=32'sd674;
                8'd44:lut=32'sd689;
                8'd45:lut=32'sd703;
                8'd46:lut=32'sd718;
                8'd47:lut=32'sd732;
                8'd48:lut=32'sd746;
                8'd49:lut=32'sd761;
                8'd50:lut=32'sd775;
                8'd51:lut=32'sd789;
                8'd52:lut=32'sd803;
                8'd53:lut=32'sd817;
                8'd54:lut=32'sd831;
                8'd55:lut=32'sd845;
                8'd56:lut=32'sd859;
                8'd57:lut=32'sd873;
                8'd58:lut=32'sd887;
                8'd59:lut=32'sd901;
                8'd60:lut=32'sd914;
                8'd61:lut=32'sd928;
                8'd62:lut=32'sd942;
                8'd63:lut=32'sd956;
                8'd64:lut=32'sd969;
                8'd65:lut=32'sd983;
                8'd66:lut=32'sd996;
                8'd67:lut=32'sd1010;
                8'd68:lut=32'sd1023;
                8'd69:lut=32'sd1036;
                8'd70:lut=32'sd1050;
                8'd71:lut=32'sd1063;
                8'd72:lut=32'sd1076;
                8'd73:lut=32'sd1090;
                8'd74:lut=32'sd1103;
                8'd75:lut=32'sd1116;
                8'd76:lut=32'sd1129;
                8'd77:lut=32'sd1142;
                8'd78:lut=32'sd1155;
                8'd79:lut=32'sd1168;
                8'd80:lut=32'sd1181;
                8'd81:lut=32'sd1194;
                8'd82:lut=32'sd1207;
                8'd83:lut=32'sd1220;
                8'd84:lut=32'sd1232;
                8'd85:lut=32'sd1245;
                8'd86:lut=32'sd1258;
                8'd87:lut=32'sd1271;
                8'd88:lut=32'sd1283;
                8'd89:lut=32'sd1296;
                8'd90:lut=32'sd1308;
                8'd91:lut=32'sd1321;
                8'd92:lut=32'sd1333;
                8'd93:lut=32'sd1346;
                8'd94:lut=32'sd1358;
                8'd95:lut=32'sd1371;
                8'd96:lut=32'sd1383;
                8'd97:lut=32'sd1395;
                8'd98:lut=32'sd1408;
                8'd99:lut=32'sd1420;
                8'd100:lut=32'sd1432;
                8'd101:lut=32'sd1444;
                8'd102:lut=32'sd1456;
                8'd103:lut=32'sd1469;
                8'd104:lut=32'sd1481;
                8'd105:lut=32'sd1493;
                8'd106:lut=32'sd1505;
                8'd107:lut=32'sd1517;
                8'd108:lut=32'sd1529;
                8'd109:lut=32'sd1541;
                8'd110:lut=32'sd1552;
                8'd111:lut=32'sd1564;
                8'd112:lut=32'sd1576;
                8'd113:lut=32'sd1588;
                8'd114:lut=32'sd1600;
                8'd115:lut=32'sd1611;
                8'd116:lut=32'sd1623;
                8'd117:lut=32'sd1635;
                8'd118:lut=32'sd1646;
                8'd119:lut=32'sd1658;
                8'd120:lut=32'sd1669;
                8'd121:lut=32'sd1681;
                8'd122:lut=32'sd1693;
                8'd123:lut=32'sd1704;
                8'd124:lut=32'sd1715;
                8'd125:lut=32'sd1727;
                8'd126:lut=32'sd1738;
                8'd127:lut=32'sd1750;
                8'd128:lut=32'sd1761;
                8'd129:lut=32'sd1772;
                8'd130:lut=32'sd1783;
                8'd131:lut=32'sd1795;
                8'd132:lut=32'sd1806;
                8'd133:lut=32'sd1817;
                8'd134:lut=32'sd1828;
                8'd135:lut=32'sd1839;
                8'd136:lut=32'sd1850;
                8'd137:lut=32'sd1862;
                8'd138:lut=32'sd1873;
                8'd139:lut=32'sd1884;
                8'd140:lut=32'sd1895;
                8'd141:lut=32'sd1906;
                8'd142:lut=32'sd1916;
                8'd143:lut=32'sd1927;
                8'd144:lut=32'sd1938;
                8'd145:lut=32'sd1949;
                8'd146:lut=32'sd1960;
                8'd147:lut=32'sd1971;
                8'd148:lut=32'sd1981;
                8'd149:lut=32'sd1992;
                8'd150:lut=32'sd2003;
                8'd151:lut=32'sd2014;
                8'd152:lut=32'sd2024;
                8'd153:lut=32'sd2035;
                8'd154:lut=32'sd2045;
                8'd155:lut=32'sd2056;
                8'd156:lut=32'sd2067;
                8'd157:lut=32'sd2077;
                8'd158:lut=32'sd2088;
                8'd159:lut=32'sd2098;
                8'd160:lut=32'sd2109;
                8'd161:lut=32'sd2119;
                8'd162:lut=32'sd2129;
                8'd163:lut=32'sd2140;
                8'd164:lut=32'sd2150;
                8'd165:lut=32'sd2160;
                8'd166:lut=32'sd2171;
                8'd167:lut=32'sd2181;
                8'd168:lut=32'sd2191;
                8'd169:lut=32'sd2201;
                8'd170:lut=32'sd2212;
                8'd171:lut=32'sd2222;
                8'd172:lut=32'sd2232;
                8'd173:lut=32'sd2242;
                8'd174:lut=32'sd2252;
                8'd175:lut=32'sd2262;
                8'd176:lut=32'sd2272;
                8'd177:lut=32'sd2282;
                8'd178:lut=32'sd2292;
                8'd179:lut=32'sd2302;
                8'd180:lut=32'sd2312;
                8'd181:lut=32'sd2322;
                8'd182:lut=32'sd2332;
                8'd183:lut=32'sd2342;
                8'd184:lut=32'sd2352;
                8'd185:lut=32'sd2362;
                8'd186:lut=32'sd2372;
                8'd187:lut=32'sd2382;
                8'd188:lut=32'sd2391;
                8'd189:lut=32'sd2401;
                8'd190:lut=32'sd2411;
                8'd191:lut=32'sd2421;
                8'd192:lut=32'sd2430;
                8'd193:lut=32'sd2440;
                8'd194:lut=32'sd2450;
                8'd195:lut=32'sd2459;
                8'd196:lut=32'sd2469;
                8'd197:lut=32'sd2479;
                8'd198:lut=32'sd2488;
                8'd199:lut=32'sd2498;
                8'd200:lut=32'sd2507;
                8'd201:lut=32'sd2517;
                8'd202:lut=32'sd2526;
                8'd203:lut=32'sd2536;
                8'd204:lut=32'sd2545;
                8'd205:lut=32'sd2555;
                8'd206:lut=32'sd2564;
                8'd207:lut=32'sd2573;
                8'd208:lut=32'sd2583;
                8'd209:lut=32'sd2592;
                8'd210:lut=32'sd2601;
                8'd211:lut=32'sd2611;
                8'd212:lut=32'sd2620;
                8'd213:lut=32'sd2629;
                8'd214:lut=32'sd2639;
                8'd215:lut=32'sd2648;
                8'd216:lut=32'sd2657;
                8'd217:lut=32'sd2666;
                8'd218:lut=32'sd2675;
                8'd219:lut=32'sd2685;
                8'd220:lut=32'sd2694;
                8'd221:lut=32'sd2703;
                8'd222:lut=32'sd2712;
                8'd223:lut=32'sd2721;
                8'd224:lut=32'sd2730;
                8'd225:lut=32'sd2739;
                8'd226:lut=32'sd2748;
                8'd227:lut=32'sd2757;
                8'd228:lut=32'sd2766;
                8'd229:lut=32'sd2775;
                8'd230:lut=32'sd2784;
                8'd231:lut=32'sd2793;
                8'd232:lut=32'sd2802;
                8'd233:lut=32'sd2811;
                8'd234:lut=32'sd2820;
                8'd235:lut=32'sd2828;
                8'd236:lut=32'sd2837;
                8'd237:lut=32'sd2846;
                8'd238:lut=32'sd2855;
                8'd239:lut=32'sd2864;
                8'd240:lut=32'sd2872;
                8'd241:lut=32'sd2881;
                8'd242:lut=32'sd2890;
                8'd243:lut=32'sd2899;
                8'd244:lut=32'sd2907;
                8'd245:lut=32'sd2916;
                8'd246:lut=32'sd2925;
                8'd247:lut=32'sd2933;
                8'd248:lut=32'sd2942;
                8'd249:lut=32'sd2951;
                8'd250:lut=32'sd2959;
                8'd251:lut=32'sd2968;
                8'd252:lut=32'sd2976;
                8'd253:lut=32'sd2985;
                8'd254:lut=32'sd2993;
                8'd255:lut=32'sd3002;
                default:lut=0;
            endcase
        end
    endfunction
    // Normalize the two independently PS-selected PGA settings.
    // Table 35 nominal gains; 3..7 require confirmation of Table 29 conflict.
    function signed [31:0] pga_db;
        input [2:0] g;
        begin
            case(g)
                3'd0:pga_db=-32'sd13979;
                3'd1:pga_db=-32'sd7959;
                3'd2:pga_db=-32'sd1938;
                3'd3:pga_db=32'sd0;
                3'd4:pga_db=32'sd6021;
                3'd5:pga_db=32'sd12041;
                3'd6:pga_db=32'sd18062;
                3'd7:pga_db=32'sd24082;
                default:pga_db=0;
            endcase
        end
    endfunction
    function signed [31:0] angle;
        input [4:0] i;
        begin
            case(i)
                5'd0:angle=32'sd45000000;
                5'd1:angle=32'sd26565051;
                5'd2:angle=32'sd14036243;
                5'd3:angle=32'sd7125016;
                5'd4:angle=32'sd3576334;
                5'd5:angle=32'sd1789911;
                5'd6:angle=32'sd895174;
                5'd7:angle=32'sd447614;
                5'd8:angle=32'sd223811;
                5'd9:angle=32'sd111906;
                5'd10:angle=32'sd55953;
                5'd11:angle=32'sd27976;
                5'd12:angle=32'sd13988;
                5'd13:angle=32'sd6994;
                5'd14:angle=32'sd3497;
                5'd15:angle=32'sd1749;
                5'd16:angle=32'sd874;
                5'd17:angle=32'sd437;
                5'd18:angle=32'sd219;
                5'd19:angle=32'sd109;
                5'd20:angle=32'sd55;
                5'd21:angle=32'sd27;
                default:angle=0;
            endcase
        end
    endfunction
    // Registered arithmetic stages. Inputs are latched or consumed at start.
    reg signed [34:0] tr,ti,fr,fi;
    reg signed [69:0] a,b,c,d;
    reg signed [35:0] a_ll,a_lh,a_hl,a_hh;
    reg signed [36:0] a_mid;
    reg signed [69:0] a_sum;
    reg signed [35:0] b_ll,b_lh,b_hl,b_hh;
    reg signed [36:0] b_mid;
    reg signed [69:0] b_sum;
    reg signed [35:0] c_ll,c_lh,c_hl,c_hh;
    reg signed [36:0] c_mid;
    reg signed [69:0] c_sum;
    reg signed [35:0] d_ll,d_lh,d_hl,d_hh;
    reg signed [36:0] d_mid;
    reg signed [69:0] d_sum;
    reg signed [70:0] dot,cross;
    reg signed [73:0] x,y,xshift,yshift;
    reg signed [31:0] z,angle_q;
    reg [4:0] iter;
    reg [4:0] state;
    reg div_go;
    wire div_busy,div_done;
    wire [16:0] ratio;
    reg [31:0] p,s;
    frac_divider phase_div(clk,rst_n,div_go,s,p,div_busy,div_done,ratio);
    reg [79:0] norm[0:3];
    reg [6:0] exponent[0:3];
    reg signed [31:0] base_log[0:3],logs[0:3];
    reg [2:0] gt,gf;
    reg good;
    integer j;
    reg signed [31:0] gain_diff,range_diff,qt,qf;
    reg [35:0] correction_q;
    reg [31:0] dividend,quotient;
    reg [10:0] remainder;
    reg [5:0] divide_count;
    reg negative;
    wire [11:0] shifted_rem={remainder,dividend[31]};
    wire take_bit=shifted_rem>=12'd1000;
    reg signed [31:0] phase_rounded,delta;
    always @(posedge clk) begin
        if(!rst_n) begin
            busy<=0;
            done<=0;
            valid<=0;
            gain_mdb<=0;
            phase_mdeg<=0;
            quality_mdb<=0;
            state<=0;
            a_ll<=0;
            a_lh<=0;
            a_hl<=0;
            a_hh<=0;
            a_mid<=0;
            a_sum<=0;
            b_ll<=0;
            b_lh<=0;
            b_hl<=0;
            b_hh<=0;
            b_mid<=0;
            b_sum<=0;
            c_ll<=0;
            c_lh<=0;
            c_hl<=0;
            c_hh<=0;
            c_mid<=0;
            c_sum<=0;
            d_ll<=0;
            d_lh<=0;
            d_hl<=0;
            d_hh<=0;
            d_mid<=0;
            d_sum<=0;
            tr<=0;
            ti<=0;
            fr<=0;
            fi<=0;
            a<=0;
            b<=0;
            c<=0;
            d<=0;
            dot<=0;
            cross<=0;
            x<=0;
            y<=0;
            xshift<=0;
            yshift<=0;
            z<=0;
            angle_q<=0;
            iter<=0;
            div_go<=0;
            p<=0;
            s<=0;
            gt<=0;
            gf<=0;
            good<=0;
            gain_diff<=0;
            range_diff<=0;
            qt<=0;
            qf<=0;
            correction_q<=0;
            dividend<=0;
            quotient<=0;
            remainder<=0;
            divide_count<=0;
            negative<=0;
            phase_rounded<=0;
            delta<=0;
            for(j=0;j<4;j=j+1) begin
                norm[j]<=0;
                exponent[j]<=0;
                base_log[j]<=0;
                logs[j]<=0;
            end
        end
        else begin
            done<=0;
            div_go<=0;
            case(state)
                0: if(start) begin
                    busy<=1;
                    valid<=0;
                    good<=peak_bin==1&&t_power>=71'd1000000&&f_power>=71'd1000000&&period_ticks!=0&&skew_ticks<period_ticks;
                    tr<=t_re;
                    ti<=t_im;
                    fr<=f_re;
                    fi<=f_im;
                    norm[0]<={9'b0,t_power};
                    norm[1]<={9'b0,f_power};
                    norm[2]<=t_total;
                    norm[3]<=f_total;
                    for(j=0;j<4;j=j+1) exponent[j]<=79;
                    gt<=gain_t;
                    gf<=gain_f;
                    p<=period_ticks;
                    s<=skew_ticks;
                    state<=1;
                end
                1: begin
                    a_ll<=$signed({1'b0,tr[16:0]})*$signed({1'b0,fr[16:0]});
                    a_lh<=$signed({1'b0,tr[16:0]})*$signed(fr[34:17]);
                    a_hl<=$signed(tr[34:17])*$signed({1'b0,fr[16:0]});
                    a_hh<=$signed(tr[34:17])*$signed(fr[34:17]);
                    b_ll<=$signed({1'b0,ti[16:0]})*$signed({1'b0,fi[16:0]});
                    b_lh<=$signed({1'b0,ti[16:0]})*$signed(fi[34:17]);
                    b_hl<=$signed(ti[34:17])*$signed({1'b0,fi[16:0]});
                    b_hh<=$signed(ti[34:17])*$signed(fi[34:17]);
                    c_ll<=$signed({1'b0,tr[16:0]})*$signed({1'b0,fi[16:0]});
                    c_lh<=$signed({1'b0,tr[16:0]})*$signed(fi[34:17]);
                    c_hl<=$signed(tr[34:17])*$signed({1'b0,fi[16:0]});
                    c_hh<=$signed(tr[34:17])*$signed(fi[34:17]);
                    d_ll<=$signed({1'b0,ti[16:0]})*$signed({1'b0,fr[16:0]});
                    d_lh<=$signed({1'b0,ti[16:0]})*$signed(fr[34:17]);
                    d_hl<=$signed(ti[34:17])*$signed({1'b0,fr[16:0]});
                    d_hh<=$signed(ti[34:17])*$signed(fr[34:17]);
                    div_go<=1;
                    state<=16;
                end
                16: begin
                    a_mid<=$signed({a_lh[35],a_lh})+$signed({a_hl[35],a_hl});
                    b_mid<=$signed({b_lh[35],b_lh})+$signed({b_hl[35],b_hl});
                    c_mid<=$signed({c_lh[35],c_lh})+$signed({c_hl[35],c_hl});
                    d_mid<=$signed({d_lh[35],d_lh})+$signed({d_hl[35],d_hl});
                    state<=17;
                end
                17: begin
                    a_sum<=($signed(a_hh)<<<34)+($signed(a_mid)<<<17);
                    b_sum<=($signed(b_hh)<<<34)+($signed(b_mid)<<<17);
                    c_sum<=($signed(c_hh)<<<34)+($signed(c_mid)<<<17);
                    d_sum<=($signed(d_hh)<<<34)+($signed(d_mid)<<<17);
                    state<=18;
                end
                18: begin
                    a<=a_sum+$signed(a_ll);
                    b<=b_sum+$signed(b_ll);
                    c<=c_sum+$signed(c_ll);
                    d<=d_sum+$signed(d_ll);
                    state<=2;
                end
                2: begin
                    dot<=$signed({a[69],a})+$signed({b[69],b});
                    cross<=$signed({c[69],c})-$signed({d[69],d});
                    state<=3;
                end
                3: begin
                    if(dot<0) begin
                        x<=-$signed(dot);
                        y<=-$signed(cross);
                        z<=cross>=0?32'sd180000000:-32'sd180000000;
                    end
                    else begin
                        x<=dot;
                        y<=cross;
                        z<=0;
                    end
                    iter<=0;
                    state<=4;
                end
                // Normalize each power in parallel, one bit per clock. Zero retains logp(0)=0.
                4: begin
                    for(j=0;j<4;j=j+1) if(!norm[j][79] && exponent[j]!=0) begin
                        norm[j]<=norm[j]<<1;
                        exponent[j]<=exponent[j]-1'b1;
                    end
                    if((norm[0][79]||exponent[0]==0)&&(norm[1][79]||exponent[1]==0)&&(norm[2][79]||exponent[2]==0)&&(norm[3][79]||exponent[3]==0)) state<=5;
                end
                5: begin
                    for(j=0;j<4;j=j+1) base_log[j]<=exponent[j]*32'd3010;
                    state<=6;
                end
                6: begin
                    for(j=0;j<4;j=j+1) logs[j]<=base_log[j]+lut(norm[j][78:71]);
                    state<=7;
                end
                7: begin
                    gain_diff<=logs[1]-logs[0];
                    range_diff<=pga_db(gt)-pga_db(gf);
                    qt<=logs[0]-logs[2];
                    qf<=logs[1]-logs[3];
                    state<=8;
                end
                8: begin
                    gain_mdb<=gain_diff+range_diff;
                    quality_mdb<=qt<qf?qt:qf;
                    state<=9;
                end
                9: begin
                    xshift<=x>>>iter;
                    yshift<=y>>>iter;
                    angle_q<=angle(iter);
                    state<=10;
                end
                10: begin
                    if(y>0) begin
                        x<=x+yshift;
                        y<=y-xshift;
                        z<=z+angle_q;
                    end
                    else if(y<0) begin
                        x<=x-yshift;
                        y<=y+xshift;
                        z<=z-angle_q;
                    end
                    if(iter==21) state<=11;
                    else begin
                        iter<=iter+1'b1;
                        state<=9;
                    end
                end
                11: if(!div_busy) begin
                    correction_q<=ratio*36'd360000;
                    negative<=z[31];
                    dividend<=z[31]?-z:z;
                    quotient<=0;
                    remainder<=0;
                    divide_count<=0;
                    state<=12;
                end
                12: begin
                    dividend<=dividend<<1;
                    quotient<={quotient[30:0],take_bit};
                    remainder<=take_bit?shifted_rem-12'd1000:shifted_rem;
                    if(divide_count==31) state<=13;
                    else divide_count<=divide_count+1'b1;
                end
                13: begin
                    phase_rounded<=negative?-$signed(quotient):$signed(quotient);
                    state<=14;
                end
                14: begin
                    delta<=phase_rounded-$signed({12'b0,correction_q[35:16]});
                    state<=15;
                end
                15: begin
                    if(delta>180000) phase_mdeg<=delta-360000;
                    else if(delta< -180000) phase_mdeg<=delta+360000;
                    else phase_mdeg<=delta;
                    valid<=good;
                    busy<=0;
                    done<=1;
                    state<=0;
                end
                default:state<=0;
            endcase
        end
    end
endmodule
