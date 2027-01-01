# DOOM generic portado do python_doom para Ruby.
#
# Por Wagner Nunes da Silva
#
# vagucs@bol.com.br
# vagucs@vagucs.com.br
# vagucs@gmail.com
#
# www.vagucs.com.br
#
# Renderer: BSP, paredes, pisos, tetos e ceu. A conta segue doom/render.py.

module Doom
  HEIGHTBITS = 12
  HEIGHTUNIT = 1 << HEIGHTBITS
  ANGLETOSKYSHIFT = 22
  SHRT_MAX = 0x7FFF
  INT_MAX = 0x7FFFFFFF
  INT_MIN = -0x7FFFFFFF

  # Cantos de R_CheckBBox, na ordem da caixa: topo, base, esquerda, direita.
  CHECKCOORD = [
    [3, 0, 2, 1], [3, 0, 2, 0], [3, 1, 2, 0], nil,
    [2, 0, 2, 1], nil, [3, 1, 3, 0], nil,
    [2, 0, 3, 1], [2, 1, 3, 1], [2, 1, 3, 0]
  ].freeze

  class ClipRange
    attr_accessor :first, :last

    def initialize(first = 0, last = 0)
      @first = first
      @last = last
    end
  end

  class Visplane
    attr_accessor :height, :picnum, :lightlevel, :minx, :maxx, :top, :bottom

    def initialize(height, picnum, lightlevel, minx, maxx)
      @height = height
      @picnum = picnum
      @lightlevel = lightlevel
      @minx = minx
      @maxx = maxx
      @top = [0xFF] * Defs::SCREENWIDTH
      @bottom = [0] * Defs::SCREENWIDTH
    end
  end

  class DrawSeg
    attr_accessor :x1, :x2, :scale1, :scale2, :silhouette, :sprtopclip, :sprbottomclip,
                  :bsilheight, :tsilheight, :curline, :scalestep, :maskedtexturecol

    def initialize
      @x1 = @x2 = @scale1 = @scale2 = @silhouette = 0
      @bsilheight = @tsilheight = @scalestep = 0
      @sprtopclip = []
      @sprbottomclip = []
      @curline = nil
      @maskedtexturecol = nil
    end
  end

  class Renderer
    attr_reader :res, :viewx, :viewy, :viewz, :viewangle, :viewcos, :viewsin,
                :projection, :centerxfrac, :centeryfrac, :viewwidth, :viewheight,
                :viewwindowx, :viewwindowy, :scaledviewwidth,
                :ylookup, :columnofs, :detailshift, :drawsegs, :fixedcolormap,
                :pspritescale, :pspriteiscale, :extralight, :scalelight

    def initialize(resources)
      Tables.init_tables
      @res = resources
      @detailshift = 0
      @viewangletox = [0] * (Defs::FINEANGLES / 2)
      @xtoviewangle = [0] * (Defs::SCREENWIDTH + 1)
      @yslope = [0] * Defs::SCREENHEIGHT
      @distscale = [0] * Defs::SCREENWIDTH
      @scalelight = Array.new(Defs::LIGHTLEVELS) { [0] * Defs::MAXLIGHTSCALE }
      @zlight = Array.new(Defs::LIGHTLEVELS) { [0] * Defs::MAXLIGHTZ }
      @walllights = [0] * Defs::MAXLIGHTSCALE
      @solidsegs = Array.new(64) { ClipRange.new }
      @newend = 0
      @visplanes = []
      @drawsegs = []
      @viewx = @viewy = @viewz = @viewangle = 0
      @viewsin = @viewcos = 0
      @extralight = 0
      @fixedcolormap = nil
      @fixedlevel = nil
      @spanstart = [0] * Defs::SCREENHEIGHT
      @cachedheight = [0] * Defs::SCREENHEIGHT
      @cacheddistance = [0] * Defs::SCREENHEIGHT
      @cachedxstep = [0] * Defs::SCREENHEIGHT
      @cachedystep = [0] * Defs::SCREENHEIGHT
      @fb = VVideo.blank
      @basexscale = 0
      @baseyscale = 0
      @rw_midtexturemid = @rw_toptexturemid = @rw_bottomtexturemid = 0
      @pixhigh = @pixlow = @pixhighstep = @pixlowstep = 0
      @worldhigh = @worldlow = 0
      set_view_size(10, 0)
    end

    def set_view_size(blocks, detail)
      blocks = blocks.clamp(3, 11)
      @detailshift = detail.to_i.zero? ? 0 : 1
      if blocks == 11
        scaled = Defs::SCREENWIDTH
        viewheight = Defs::SCREENHEIGHT
      else
        scaled = blocks * 32
        viewheight = (blocks * 168 / 10) & ~7
      end
      @scaledviewwidth = scaled
      @viewwidth = scaled >> @detailshift
      @viewheight = viewheight
      @centerx = @viewwidth / 2
      @centery = @viewheight / 2
      @centerxfrac = @centerx << Defs::FRACBITS
      @centeryfrac = @centery << Defs::FRACBITS
      @projection = @centerxfrac
      @pspritescale = Defs::FRACUNIT * @viewwidth / Defs::SCREENWIDTH
      @pspriteiscale = Defs::FRACUNIT * Defs::SCREENWIDTH / [@viewwidth, 1].max
      @viewwindowx = (Defs::SCREENWIDTH - scaled) >> 1
      @viewwindowy = scaled == Defs::SCREENWIDTH ? 0 : (Defs::SCREENHEIGHT - Defs::SBARHEIGHT - viewheight) >> 1
      @ylookup = Array.new(Defs::SCREENHEIGHT) { |i| (i + @viewwindowy) * Defs::SCREENWIDTH }
      @columnofs = Array.new(Defs::SCREENWIDTH) { |i| @viewwindowx + i }
      @ceilingclip = [0] * [@viewwidth, 1].max
      @floorclip = [0] * [@viewwidth, 1].max
      init_mapping
      init_slopes
      init_lights
    end

    def setup_frame(x, y, z, angle, extra_light = 0, fixed_index = 0)
      @viewx = x
      @viewy = y
      @viewz = z
      @viewangle = Compat.as_u32(angle)
      @viewsin = Tables.fine_sin(@viewangle)
      @viewcos = Tables.fine_cos(@viewangle)
      @extralight = extra_light
      @fixedlevel = fixed_index.zero? ? nil : fixed_index
      @fixedcolormap = @fixedlevel && @res.colormap(fixed_index)
      @cachedheight.fill(0)
      ang = Compat.ushr(Compat.as_u32(@viewangle - Defs::ANG90), Defs::ANGLETOFINESHIFT) & Defs::FINEMASK
      cx = @centerxfrac.zero? ? 1 : @centerxfrac
      @basexscale = Compat.fixed_div(Tables.finesine[(ang + Defs::FINEANGLES / 4) & Defs::FINEMASK], cx)
      @baseyscale = -Compat.fixed_div(Tables.finesine[ang], cx)
    end

    def render(world, fb)
      @fb = fb
      @visplanes = []
      @drawsegs = []
      world.validcount += 1
      clear_clip
      if world.nodes.empty?
        subsector(world, 0)
      else
        render_bsp_node(world, world.numnodes - 1)
      end
      draw_planes
    end

    def draw_masked
      @drawsegs.reverse_each do |ds|
        render_masked_seg_range(ds, ds.x1, ds.x2) if ds.maskedtexturecol && !ds.maskedtexturecol.empty?
      end
    end

    private

    def tex?(n)
      !n.nil? && !n.zero?
    end

    def init_mapping
      focallength = Compat.fixed_div(
        @centerxfrac,
        Tables.finetangent[Defs::FINEANGLES / 4 + Defs::FIELDOFVIEW / 2]
      )
      half = Defs::FINEANGLES / 2
      half.times do |i|
        ft = Tables.finetangent[i]
        t = if ft > Defs::FRACUNIT * 2
              -1
            elsif ft < -Defs::FRACUNIT * 2
              @viewwidth + 1
            else
              value = Compat.as_i32(@centerxfrac - Compat.fixed_mul(ft, focallength) + Defs::FRACUNIT - 1) >> Defs::FRACBITS
              value.clamp(-1, @viewwidth + 1)
            end
        @viewangletox[i] = t
      end
      (@viewwidth + 1).times do |x|
        i = 0
        i += 1 while i < half && @viewangletox[i] > x
        @xtoviewangle[x] = Compat.as_u32((i << Defs::ANGLETOFINESHIFT) - Defs::ANG90)
      end
      half.times do |i|
        if @viewangletox[i] == -1
          @viewangletox[i] = 0
        elsif @viewangletox[i] == @viewwidth + 1
          @viewangletox[i] = @viewwidth
        end
      end
      @clipangle = @xtoviewangle[0]
    end

    def init_lights
      Defs::LIGHTLEVELS.times do |i|
        startmap = ((Defs::LIGHTLEVELS - 1 - i) * 2) * Defs::NUMCOLORMAPS / Defs::LIGHTLEVELS
        Defs::MAXLIGHTZ.times do |j|
          scale = Compat.fixed_div((Defs::SCREENWIDTH / 2 * Defs::FRACUNIT), (j + 1) << Defs::LIGHTZSHIFT) >> Defs::LIGHTSCALESHIFT
          level = startmap - scale / 2
          @zlight[i][j] = level.clamp(0, Defs::NUMCOLORMAPS - 1)
        end
        vw = [@viewwidth << @detailshift, 1].max
        Defs::MAXLIGHTSCALE.times do |j|
          level = startmap - (j * Defs::SCREENWIDTH / vw / 2)
          @scalelight[i][j] = level.clamp(0, Defs::NUMCOLORMAPS - 1)
        end
      end
    end

    def init_slopes
      @viewheight.times do |i|
        dy = (((i - @centery) << Defs::FRACBITS) + Defs::FRACUNIT / 2).abs
        dy = 1 if dy < 1
        @yslope[i] = Compat.fixed_div(((@viewwidth << @detailshift) / 2) * Defs::FRACUNIT, dy)
      end
      @viewwidth.times do |i|
        cosadj = Compat.abs_fixed(Tables.fine_cos(@xtoviewangle[i]))
        @distscale[i] = Compat.fixed_div(Defs::FRACUNIT, [cosadj, 1].max)
      end
    end

    def point_to_angle(x, y)
      x = Compat.as_i32(x - @viewx)
      y = Compat.as_i32(y - @viewy)
      return 0 if x.zero? && y.zero?
      if x >= 0
        if y >= 0
          return Tables.tantoangle[Tables.slope_div(y, x)] if x > y

          return Compat.as_u32(Defs::ANG90 - 1 - Tables.tantoangle[Tables.slope_div(x, y)])
        end
        y = -y
        return Compat.as_u32(-Tables.tantoangle[Tables.slope_div(y, x)]) if x > y

        return Compat.as_u32(0xC0000000 + Tables.tantoangle[Tables.slope_div(x, y)])
      end
      x = -x
      if y >= 0
        return Compat.as_u32(Defs::ANG180 - 1 - Tables.tantoangle[Tables.slope_div(y, x)]) if x > y

        return Compat.as_u32(Defs::ANG90 + Tables.tantoangle[Tables.slope_div(x, y)])
      end
      y = -y
      return Compat.as_u32(Defs::ANG180 + Tables.tantoangle[Tables.slope_div(y, x)]) if x > y

      Compat.as_u32(0xC0000000 - 1 - Tables.tantoangle[Tables.slope_div(x, y)])
    end

    def point_on_side(x, y, node)
      dx = Compat.as_i32(x - node.x)
      dy = Compat.as_i32(y - node.y)
      left = Compat.as_i32(node.dy >> 16) * dx
      right = dy * Compat.as_i32(node.dx >> 16)
      right >= left ? 1 : 0
    end

    def scale_from_global_angle(visangle)
      anglea = Compat.as_u32(Defs::ANG90 + Compat.as_u32(visangle - @viewangle))
      angleb = Compat.as_u32(Defs::ANG90 + Compat.as_u32(visangle - @rw_normalangle))
      sinea = Tables.finesine[(anglea >> Defs::ANGLETOFINESHIFT) & Defs::FINEMASK]
      sineb = Tables.finesine[(angleb >> Defs::ANGLETOFINESHIFT) & Defs::FINEMASK]
      num = Compat.fixed_mul(@projection, sineb) << @detailshift
      den = Compat.fixed_mul(@rw_distance, sinea)
      if den > (num >> 16) && !den.zero?
        scale = Compat.fixed_div(num, den)
        scale = 64 * Defs::FRACUNIT if scale > 64 * Defs::FRACUNIT
        scale = 256 if scale < 256
      else
        scale = 64 * Defs::FRACUNIT
      end
      scale
    end

    def clear_clip
      @solidsegs[0].first = -0x7FFFFFFF
      @solidsegs[0].last = -1
      @solidsegs[1].first = @viewwidth
      @solidsegs[1].last = 0x7FFFFFFF
      @newend = 2
      @viewwidth.times do |i|
        @floorclip[i] = @viewheight
        @ceilingclip[i] = -1
      end
    end

    def find_plane(height, picnum, lightlevel)
      if picnum == @res.skyflatnum
        height = 0
        lightlevel = 0
      end
      @visplanes.each do |p|
        return p if p.height == height && p.picnum == picnum && p.lightlevel == lightlevel
      end
      p = Visplane.new(height, picnum, lightlevel, @viewwidth, -1)
      @visplanes << p
      p
    end

    def check_plane(pl, start, stop)
      return find_plane(0, 0, 0) if pl.nil?

      if start < pl.minx
        intrl = pl.minx
        unionl = start
      else
        unionl = pl.minx
        intrl = start
      end
      if stop > pl.maxx
        intrh = pl.maxx
        unionh = stop
      else
        unionh = pl.maxx
        intrh = stop
      end
      x = intrl
      while x <= intrh
        break if x >= 0 && x < Defs::SCREENWIDTH && pl.top[x] != 0xFF

        x += 1
      end
      if x > intrh
        pl.minx = unionl
        pl.maxx = unionh
        return pl
      end
      dup_plane(pl, start, stop)
    end

    def dup_plane(src, start, stop)
      p = Visplane.new(src.height, src.picnum, src.lightlevel, start, stop)
      @visplanes << p
      p
    end

    def render_bsp_node(world, bspnum)
      if (bspnum & Defs::NF_SUBSECTOR) != 0 || bspnum.negative?
        subsector(world, bspnum == -1 ? 0 : (bspnum & ~Defs::NF_SUBSECTOR))
        return
      end
      node = world.nodes[bspnum]
      side = point_on_side(@viewx, @viewy, node)
      render_bsp_node(world, node.children[side])
      # So desce no lado de tras se a caixa dele aparece na tela.
      render_bsp_node(world, node.children[side ^ 1]) if check_bbox(node.bbox[side ^ 1])
    end

    # R_CheckBBox: a caixa [topo, base, esquerda, direita] tem coluna livre?
    def check_bbox(box)
      top, bottom, left, right = box
      boxx = if @viewx <= left then 0
             elsif @viewx < right then 1
             else 2
             end
      boxy = if @viewy >= top then 0
             elsif @viewy > bottom then 1
             else 2
             end
      pick = CHECKCOORD[(boxy << 2) + boxx]
      return true if pick.nil?

      angle1 = Compat.as_u32(point_to_angle(box[pick[0]], box[pick[1]]) - @viewangle)
      angle2 = Compat.as_u32(point_to_angle(box[pick[2]], box[pick[3]]) - @viewangle)
      span = Compat.as_u32(angle1 - angle2)
      return true if span >= Defs::ANG180

      clip2 = Compat.as_u32(2 * @clipangle)
      tspan = Compat.as_u32(angle1 + @clipangle)
      if tspan > clip2
        return false if Compat.as_u32(tspan - clip2) >= span

        angle1 = @clipangle
      end
      tspan = Compat.as_u32(@clipangle - angle2)
      if tspan > clip2
        return false if Compat.as_u32(tspan - clip2) >= span

        angle2 = Compat.as_u32(-@clipangle)
      end
      mask = Defs::FINEANGLES / 2 - 1
      x1 = @viewangletox[(Compat.as_u32(angle1 + Defs::ANG90) >> Defs::ANGLETOFINESHIFT) & mask]
      x2 = @viewangletox[(Compat.as_u32(angle2 + Defs::ANG90) >> Defs::ANGLETOFINESHIFT) & mask]
      return false if x1 == x2

      x2 -= 1
      start = 0
      start += 1 while @solidsegs[start].last < x2
      !(x1 >= @solidsegs[start].first && x2 <= @solidsegs[start].last)
    end

    def subsector(world, num)
      sub = world.subsectors[num]
      front = @frontsector = sub.sector
      # Marca o setor visto neste quadro: os sprites so saem dos setores marcados.
      front.validcount = world.validcount
      light = (front.lightlevel >> 4) + @extralight
      light = light.clamp(0, Defs::LIGHTLEVELS - 1)
      @walllights = @scalelight[light]
      # Sem plano do lado errado dos olhos.
      @floorplane = if front.floorheight < @viewz
                      find_plane(front.floorheight, front.floorpic, front.lightlevel)
                    end
      @ceilingplane = if front.ceilingheight > @viewz || front.ceilingpic == @res.skyflatnum
                        find_plane(front.ceilingheight, front.ceilingpic, front.lightlevel)
                      end
      line = sub.firstline
      sub.numlines.times do
        add_line(world.segs[line])
        line += 1
      end
    end

    def add_line(line)
      @curline = line
      angle1 = point_to_angle(line.v1.x, line.v1.y)
      angle2 = point_to_angle(line.v2.x, line.v2.y)
      span = Compat.as_u32(angle1 - angle2)
      return if span >= Defs::ANG180

      @rw_angle1 = angle1
      angle1 = Compat.as_u32(angle1 - @viewangle)
      angle2 = Compat.as_u32(angle2 - @viewangle)
      tspan = Compat.as_u32(angle1 + @clipangle)
      if tspan > Compat.as_u32(2 * @clipangle)
        tspan = Compat.as_u32(tspan - 2 * @clipangle)
        return if tspan >= span

        angle1 = @clipangle
      end
      tspan = Compat.as_u32(@clipangle - angle2)
      if tspan > Compat.as_u32(2 * @clipangle)
        tspan = Compat.as_u32(tspan - 2 * @clipangle)
        return if tspan >= span

        angle2 = Compat.as_u32(-@clipangle)
      end
      mask = Defs::FINEANGLES / 2 - 1
      x1 = @viewangletox[Compat.ushr(Compat.as_u32(angle1 + Defs::ANG90), Defs::ANGLETOFINESHIFT) & mask]
      x2 = @viewangletox[Compat.ushr(Compat.as_u32(angle2 + Defs::ANG90), Defs::ANGLETOFINESHIFT) & mask]
      return if x1 == x2

      @backsector = line.backsector
      if @backsector.nil? || @backsector.ceilingheight <= @frontsector.floorheight || @backsector.floorheight >= @frontsector.ceilingheight
        clip_solid(x1, x2 - 1)
      else
        clip_pass(x1, x2 - 1)
      end
    end

    def clip_solid(first, last)
      return if first > last

      start = 0
      start += 1 while start < @newend && @solidsegs[start].last < first - 1
      if start >= @newend
        store_wall_range(first, last)
        return
      end
      if first < @solidsegs[start].first
        if last < @solidsegs[start].first - 1
          store_wall_range(first, last)
          @solidsegs.insert(start, ClipRange.new(first, last))
          @newend += 1
          @solidsegs << ClipRange.new if @newend > @solidsegs.length
          return
        end
        store_wall_range(first, @solidsegs[start].first - 1)
        @solidsegs[start].first = first
      end
      return if last <= @solidsegs[start].last

      nexti = start
      while nexti + 1 < @newend && last >= @solidsegs[nexti + 1].first - 1
        store_wall_range(@solidsegs[nexti].last + 1, @solidsegs[nexti + 1].first - 1)
        nexti += 1
        if last <= @solidsegs[nexti].last
          @solidsegs[start].last = @solidsegs[nexti].last
          crunch_solid(start, nexti)
          return
        end
      end
      store_wall_range(@solidsegs[nexti].last + 1, last)
      @solidsegs[start].last = last
      crunch_solid(start, nexti)
    end

    def crunch_solid(start, nexti)
      return if nexti == start

      tail = @solidsegs[(nexti + 1)...@newend]
      @solidsegs.slice!(start + 1, @newend - start - 1)
      @solidsegs.insert(start + 1, *tail)
      @newend = start + 1 + tail.length
      @solidsegs << ClipRange.new while @solidsegs.length < 64
    end

    def clip_pass(first, last)
      return if first > last

      start = 0
      start += 1 while start < @newend && @solidsegs[start].last < first - 1
      if start >= @newend
        store_wall_range(first, last)
        return
      end
      if first < @solidsegs[start].first
        if last < @solidsegs[start].first - 1
          store_wall_range(first, last)
          return
        end
        store_wall_range(first, @solidsegs[start].first - 1)
      end
      return if last <= @solidsegs[start].last

      nexti = start
      while nexti + 1 < @newend && last >= @solidsegs[nexti + 1].first - 1
        store_wall_range(@solidsegs[nexti].last + 1, @solidsegs[nexti + 1].first - 1)
        nexti += 1
        return if last <= @solidsegs[nexti].last
      end
      store_wall_range(@solidsegs[nexti].last + 1, last)
    end

    def store_wall_range(start, stop)
      return if start > stop

      line = @curline
      linedef = line.linedef
      sidedef = line.sidedef
      linedef.flags |= Defs::ML_MAPPED
      @rw_normalangle = Compat.as_u32(line.angle + Defs::ANG90)
      offsetangle = Compat.as_u32(@rw_normalangle - @rw_angle1)
      offsetangle = Compat.as_u32(-offsetangle) if offsetangle > Defs::ANG180
      offsetangle = Defs::ANG90 if offsetangle > Defs::ANG90
      distangle = Compat.as_u32(Defs::ANG90 - offsetangle)
      hyp = point_to_dist(line.v1.x, line.v1.y)
      @rw_distance = Compat.fixed_mul(hyp, Tables.finesine[(distangle >> Defs::ANGLETOFINESHIFT) & Defs::FINEMASK])
      @rw_x = start
      @rw_start = start
      @rw_stopx = stop + 1
      @rw_scale = scale_from_global_angle(Compat.as_u32(@viewangle + @xtoviewangle[start]))
      if stop > start
        scale2 = scale_from_global_angle(Compat.as_u32(@viewangle + @xtoviewangle[stop]))
        # Trunca para zero, como no C; o / do Ruby arredonda para baixo.
        diff = scale2 - @rw_scale
        @rw_scalestep = diff.negative? ? -(-diff / (stop - start)) : diff / (stop - start)
      else
        @rw_scalestep = 0
      end
      @worldtop = @frontsector.ceilingheight - @viewz
      @worldbottom = @frontsector.floorheight - @viewz
      @midtexture = @toptexture = @bottomtexture = 0
      @maskedtexture = false
      @maskedtexturecol = nil
      if @backsector.nil?
        @midtexture = sidedef.midtexture
        @markfloor = @markceiling = true
        if (linedef.flags & Defs::ML_DONTPEGBOTTOM) != 0
          vtop = @frontsector.floorheight + @res.texture_height(@midtexture)
          @rw_midtexturemid = vtop - @viewz
        else
          @rw_midtexturemid = @worldtop
        end
        @rw_midtexturemid += sidedef.rowoffset
      else
        @worldhigh = @backsector.ceilingheight - @viewz
        @worldlow = @backsector.floorheight - @viewz
        if @frontsector.ceilingpic == @res.skyflatnum && @backsector.ceilingpic == @res.skyflatnum
          @worldtop = @worldhigh
        end
        @markfloor = @worldlow != @worldbottom || @backsector.floorpic != @frontsector.floorpic || @backsector.lightlevel != @frontsector.lightlevel
        @markceiling = @worldhigh != @worldtop || @backsector.ceilingpic != @frontsector.ceilingpic || @backsector.lightlevel != @frontsector.lightlevel
        if @backsector.ceilingheight <= @frontsector.floorheight || @backsector.floorheight >= @frontsector.ceilingheight
          @markceiling = @markfloor = true
        end
        if @worldhigh < @worldtop
          @toptexture = sidedef.toptexture
          if (linedef.flags & Defs::ML_DONTPEGTOP) != 0
            @rw_toptexturemid = @worldtop
          else
            vtop = @backsector.ceilingheight + @res.texture_height(tex?(@toptexture) ? @toptexture : 0)
            @rw_toptexturemid = vtop - @viewz
          end
        end
        if @worldlow > @worldbottom
          @bottomtexture = sidedef.bottomtexture
          @rw_bottomtexturemid = (linedef.flags & Defs::ML_DONTPEGBOTTOM) != 0 ? @worldtop : @worldlow
        end
        @rw_toptexturemid += sidedef.rowoffset
        @rw_bottomtexturemid += sidedef.rowoffset
        if tex?(sidedef.midtexture)
          @maskedtexture = true
          @maskedtexturecol = [SHRT_MAX] * (stop - start + 1)
        end
      end
      @segtextured = tex?(@midtexture) || tex?(@toptexture) || tex?(@bottomtexture) || @maskedtexture
      if @segtextured
        offsetangle = Compat.as_u32(@rw_normalangle - @rw_angle1)
        offsetangle = Compat.as_u32(-offsetangle) if offsetangle > Defs::ANG180
        @rw_offset = Compat.fixed_mul(hyp, Tables.finesine[(offsetangle >> Defs::ANGLETOFINESHIFT) & Defs::FINEMASK])
        @rw_offset = -@rw_offset if Compat.as_u32(@rw_normalangle - @rw_angle1) < Defs::ANG180
        @rw_offset += sidedef.textureoffset + line.offset
        @rw_centerangle = Compat.as_u32(Defs::ANG90 + @viewangle - @rw_normalangle)
      end
      @markfloor = false if @frontsector.floorheight >= @viewz
      if @frontsector.ceilingheight <= @viewz && @frontsector.ceilingpic != @res.skyflatnum
        @markceiling = false
      end
      @ceilingplane = check_plane(@ceilingplane, start, stop) if @markceiling && @ceilingplane
      @floorplane = check_plane(@floorplane, start, stop) if @markfloor && @floorplane
      @worldtop >>= 4
      @worldbottom >>= 4
      @topstep = -Compat.fixed_mul(@rw_scalestep, @worldtop)
      @topfrac = (@centeryfrac >> 4) - Compat.fixed_mul(@worldtop, @rw_scale)
      @bottomstep = -Compat.fixed_mul(@rw_scalestep, @worldbottom)
      @bottomfrac = (@centeryfrac >> 4) - Compat.fixed_mul(@worldbottom, @rw_scale)
      unless @backsector.nil?
        @worldhigh >>= 4
        @worldlow >>= 4
        if @worldhigh < @worldtop
          @pixhigh = (@centeryfrac >> 4) - Compat.fixed_mul(@worldhigh, @rw_scale)
          @pixhighstep = -Compat.fixed_mul(@rw_scalestep, @worldhigh)
        end
        if @worldlow > @worldbottom
          @pixlow = (@centeryfrac >> 4) - Compat.fixed_mul(@worldlow, @rw_scale)
          @pixlowstep = -Compat.fixed_mul(@rw_scalestep, @worldlow)
        end
      end
      scale1 = @rw_scale
      render_seg_loop
      push_drawseg(start, stop, scale1)
    end

    def push_drawseg(start, stop, scale1)
      ds = DrawSeg.new
      ds.x1 = start
      ds.x2 = stop
      ds.scale1 = scale1
      ds.scale2 = scale1 + @rw_scalestep * [0, stop - start].max
      ds.curline = @curline
      ds.scalestep = @rw_scalestep
      ds.maskedtexturecol = @maskedtexturecol
      if @backsector.nil?
        ds.silhouette = Defs::SIL_BOTH
        ds.bsilheight = INT_MAX
        ds.tsilheight = INT_MIN
        width = stop - start + 1
        ds.sprtopclip = [@viewheight] * width
        ds.sprbottomclip = [-1] * width
      else
        ds.silhouette = Defs::SIL_NONE
        if @frontsector.floorheight > @backsector.floorheight
          ds.silhouette = Defs::SIL_BOTTOM
          ds.bsilheight = @frontsector.floorheight
        elsif @backsector.floorheight > @viewz
          ds.silhouette = Defs::SIL_BOTTOM
          ds.bsilheight = INT_MAX
        end
        if @frontsector.ceilingheight < @backsector.ceilingheight
          ds.silhouette |= Defs::SIL_TOP
          ds.tsilheight = @frontsector.ceilingheight
        elsif @backsector.ceilingheight < @viewz
          ds.silhouette |= Defs::SIL_TOP
          ds.tsilheight = INT_MIN
        end
        if @backsector.ceilingheight <= @frontsector.floorheight
          ds.silhouette |= Defs::SIL_BOTTOM
          ds.bsilheight = INT_MAX
          # Porta fechada: nada atras dela aparece.
          bottomclip = [-1] * (stop - start + 1)
        end
        if @backsector.floorheight >= @frontsector.ceilingheight
          ds.silhouette |= Defs::SIL_TOP
          ds.tsilheight = INT_MIN
          topclip = [@viewheight] * (stop - start + 1)
        end
        ds.sprtopclip = topclip || @ceilingclip[start..stop]
        ds.sprbottomclip = bottomclip || @floorclip[start..stop]
        if @maskedtexture
          if (ds.silhouette & Defs::SIL_TOP).zero?
            ds.silhouette |= Defs::SIL_TOP
            ds.tsilheight = INT_MIN
          end
          if (ds.silhouette & Defs::SIL_BOTTOM).zero?
            ds.silhouette |= Defs::SIL_BOTTOM
            ds.bsilheight = INT_MAX
          end
        end
      end
      @drawsegs << ds
    end

    def point_to_dist(x, y)
      dx = Compat.abs_fixed(x - @viewx)
      dy = Compat.abs_fixed(y - @viewy)
      dx, dy = dy, dx if dy > dx
      return 0 if dx.zero?

      frac = Compat.fixed_div(dy, dx)
      ang = (Tables.tantoangle[[frac >> Defs::DBITS, 2048].min] + Defs::ANG90) >> Defs::ANGLETOFINESHIFT
      Compat.fixed_div(dx, Tables.finesine[ang & Defs::FINEMASK])
    end

    def render_seg_loop
      # Roda uma vez por coluna da tela: os campos ficam em variaveis locais.
      x = @rw_x
      stopx = @rw_stopx
      start = @rw_start
      scale = @rw_scale
      scalestep = @rw_scalestep
      topfrac = @topfrac
      topstep = @topstep
      bottomfrac = @bottomfrac
      bottomstep = @bottomstep
      midtex = tex?(@midtexture) ? @midtexture : nil
      toptex = tex?(@toptexture) ? @toptexture : nil
      bottomtex = tex?(@bottomtexture) ? @bottomtexture : nil
      pixhigh = @pixhigh
      pixhighstep = @pixhighstep
      pixlow = @pixlow
      pixlowstep = @pixlowstep
      cclip = @ceilingclip
      fclip = @floorclip
      markceiling = @markceiling
      markfloor = @markfloor
      if markceiling && @ceilingplane
        ctop = @ceilingplane.top
        cbottom = @ceilingplane.bottom
      end
      if markfloor && @floorplane
        ftop = @floorplane.top
        fbottom = @floorplane.bottom
      end
      textured = @segtextured
      center = @rw_centerangle
      offset = @rw_offset
      distance = @rw_distance
      xtoview = @xtoviewangle
      tangent = Tables.finetangent
      walllights = @walllights
      fixed = @fixedcolormap
      res = @res
      masked = @maskedtexture ? @maskedtexturecol : nil
      viewheight = @viewheight
      column = iscale = 0
      cm = nil
      while x < stopx
        cc = cclip[x]
        fc = fclip[x]
        yl = (topfrac + HEIGHTUNIT - 1) >> HEIGHTBITS
        yl = cc + 1 if yl <= cc
        if ctop
          bottom = yl <= fc ? yl - 1 : fc - 1
          if cc < bottom
            ctop[x] = cc + 1
            cbottom[x] = bottom
          end
        end
        yh = bottomfrac >> HEIGHTBITS
        yh = fc - 1 if yh >= fc
        if ftop
          top = yh >= cc ? yh + 1 : cc + 1
          if top < fc
            ftop[x] = top
            fbottom[x] = fc - 1
          end
        end
        if textured
          tanv = tangent[((center + xtoview[x]) >> Defs::ANGLETOFINESHIFT) & (Defs::FINEANGLES / 2 - 1)]
          column = (offset - Compat.fixed_mul(tanv, distance)) >> Defs::FRACBITS
          index = (scale & 0xFFFFFFFF) >> Defs::LIGHTSCALESHIFT
          index = Defs::MAXLIGHTSCALE - 1 if index >= Defs::MAXLIGHTSCALE
          cm = fixed || res.colormap(walllights[index])
          iscale = scale.zero? ? 0 : 0xFFFFFFFF / scale
        end
        if midtex
          put_column(x, yl, yh, @rw_midtexturemid, iscale, res.get_column(midtex, column), cm) if yl <= yh
          cclip[x] = viewheight
          fclip[x] = -1
        else
          if toptex
            mid = pixhigh >> HEIGHTBITS
            pixhigh += pixhighstep
            mid = fc - 1 if mid >= fc
            if mid >= yl
              put_column(x, yl, mid, @rw_toptexturemid, iscale, res.get_column(toptex, column), cm)
              cc = mid
            else
              cc = yl - 1
            end
            cclip[x] = cc
          elsif markceiling
            cclip[x] = cc = yl - 1
          end
          if bottomtex
            mid = (pixlow + HEIGHTUNIT - 1) >> HEIGHTBITS
            pixlow += pixlowstep
            mid = cc + 1 if mid <= cc
            if mid <= yh
              put_column(x, mid, yh, @rw_bottomtexturemid, iscale, res.get_column(bottomtex, column), cm)
              fclip[x] = mid
            else
              fclip[x] = yh + 1
            end
          elsif markfloor
            fclip[x] = yh + 1
          end
          masked[x - start] = column if masked
        end
        scale += scalestep
        topfrac += topstep
        bottomfrac += bottomstep
        x += 1
      end
    end

    # R_DrawColumn / R_DrawColumnLow. src tem sempre 128 bytes e cm, 256.
    def put_column(x, yl, yh, texturemid, step, src, cm)
      fb = @fb
      count = yh - yl + 1
      frac = (texturemid + (yl - @centery) * step) & 0x7FFFFF
      if @detailshift.zero?
        dest = @ylookup[yl] + @columnofs[x]
        while count.positive?
          fb.setbyte(dest, cm.getbyte(src.getbyte((frac >> 16) & 127)))
          dest += Defs::SCREENWIDTH
          frac += step
          count -= 1
        end
      else
        dest = @ylookup[yl] + @columnofs[x << 1]
        while count.positive?
          val = cm.getbyte(src.getbyte((frac >> 16) & 127))
          fb.setbyte(dest, val)
          fb.setbyte(dest + 1, val)
          dest += Defs::SCREENWIDTH
          frac += step
          count -= 1
        end
      end
    end

    def draw_column
      put_column(@dc_x, @dc_yl, @dc_yh, @dc_texturemid, @dc_iscale, @dc_source, @dc_colormap)
    end

    def render_masked_seg_range(ds, x1, x2)
      return if ds.maskedtexturecol.nil? || ds.curline.nil?

      line = ds.curline
      front = line.frontsector
      back = line.backsector
      sidedef = line.sidedef
      texnum = sidedef ? sidedef.midtexture : 0
      return unless tex?(texnum) && back && front

      lightnum = (front.lightlevel >> 4) + @extralight
      lightnum -= 1 if line.v1.y == line.v2.y
      lightnum += 1 if line.v1.x == line.v2.x
      lightnum = lightnum.clamp(0, Defs::LIGHTLEVELS - 1)
      walllights = @scalelight[lightnum]
      if (line.linedef.flags & Defs::ML_DONTPEGBOTTOM) != 0
        dc_texturemid = front.floorheight > back.floorheight ? front.floorheight : back.floorheight
        dc_texturemid = dc_texturemid + @res.texture_height(texnum) - @viewz
      else
        dc_texturemid = front.ceilingheight < back.ceilingheight ? front.ceilingheight : back.ceilingheight
        dc_texturemid -= @viewz
      end
      dc_texturemid += sidedef.rowoffset
      spryscale = ds.scale1 + (x1 - ds.x1) * ds.scalestep
      (x1..x2).each do |dc_x|
        i = dc_x - ds.x1
        if i.negative? || i >= ds.maskedtexturecol.length
          spryscale += ds.scalestep
          next
        end
        tcol = ds.maskedtexturecol[i]
        if tcol != SHRT_MAX
          index = spryscale.positive? ? Compat.ushr(spryscale, Defs::LIGHTSCALESHIFT) : 0
          index = Defs::MAXLIGHTSCALE - 1 if index >= Defs::MAXLIGHTSCALE
          @dc_colormap = @fixedcolormap || @res.colormap(walllights[index])
          @dc_x = dc_x
          @dc_iscale = spryscale.zero? ? 0 : 0xFFFFFFFF / spryscale
          @dc_texturemid = dc_texturemid
          sprtopscreen = @centeryfrac - Compat.fixed_mul(dc_texturemid, spryscale)
          mceil = i < ds.sprtopclip.length ? ds.sprtopclip[i] : -1
          mfloor = i < ds.sprbottomclip.length ? ds.sprbottomclip[i] : @viewheight
          draw_masked_column(@res.column_posts(texnum, tcol), sprtopscreen, spryscale, mceil, mfloor)
          ds.maskedtexturecol[i] = SHRT_MAX
        end
        spryscale += ds.scalestep
      end
    end

    def draw_masked_column(posts, sprtopscreen, spryscale, mceil, mfloor)
      basemid = @dc_texturemid
      posts.each do |topdelta, pixels|
        next if pixels.nil? || pixels.empty?

        topscreen = sprtopscreen + spryscale * topdelta
        bottomscreen = topscreen + spryscale * pixels.bytesize
        yl = (topscreen + Defs::FRACUNIT - 1) >> Defs::FRACBITS
        yh = (bottomscreen - 1) >> Defs::FRACBITS
        yh = mfloor - 1 if yh >= mfloor
        yl = mceil + 1 if yl <= mceil
        yl = 0 if yl.negative?
        yh = @viewheight - 1 if yh >= @viewheight
        next if yl > yh

        src = pixels.bytesize >= 128 ? pixels.byteslice(0, 128) : pixels + ("\0" * (128 - pixels.bytesize)).b
        @dc_yl = yl
        @dc_yh = yh
        @dc_source = src
        @dc_texturemid = basemid - (topdelta << Defs::FRACBITS)
        draw_column
      end
      @dc_texturemid = basemid
    end

    # R_DrawPlanes: piso e teto por faixas horizontais (R_MakeSpans + R_MapPlane).
    def draw_planes
      @visplanes.each do |pl|
        next if pl.minx > pl.maxx

        if pl.picnum == @res.skyflatnum
          draw_sky(pl)
          next
        end
        planeheight = Compat.abs_fixed(pl.height - @viewz)
        next if planeheight.zero?

        light = ((pl.lightlevel >> 4) + @extralight).clamp(0, Defs::LIGHTLEVELS - 1)
        make_spans(pl, planeheight, @zlight[light], @res.lit_flats(pl.picnum))
      end
    end

    def draw_sky(pl)
      step = 9 * Defs::FRACUNIT / 10
      cm = @res.colormap(0)
      x = pl.minx
      while x <= pl.maxx
        yl = pl.top[x]
        yh = pl.bottom[x]
        if yl <= yh && yl < 0xFF
          ang = Compat.as_u32(@viewangle + @xtoviewangle[x]) >> ANGLETOSKYSHIFT
          put_column(x, yl, yh, 100 * Defs::FRACUNIT, step, @res.get_column(@res.skytexture, ang), cm)
        end
        x += 1
      end
    end

    def make_spans(pl, planeheight, zlight, lit)
      top = pl.top
      bottom = pl.bottom
      spanstart = @spanstart
      stop = pl.maxx + 1
      x = pl.minx
      t1 = 0xFF
      b1 = 0
      while x <= stop
        # Uma coluna alem da ultima fecha as faixas abertas.
        if x < stop
          t2 = top[x]
          b2 = bottom[x]
        else
          t2 = 0xFF
          b2 = 0
        end
        next_t = t2
        next_b = b2
        while t1 < t2 && t1 <= b1
          map_plane(t1, spanstart[t1], x - 1, planeheight, zlight, lit)
          t1 += 1
        end
        while b1 > b2 && b1 >= t1
          map_plane(b1, spanstart[b1], x - 1, planeheight, zlight, lit)
          b1 -= 1
        end
        while t2 < t1 && t2 <= b2
          spanstart[t2] = x
          t2 += 1
        end
        while b2 > b1 && b2 >= t2
          spanstart[b2] = x
          b2 -= 1
        end
        t1 = next_t
        b1 = next_b
        x += 1
      end
    end

    # R_MapPlane + R_DrawSpan: a conta cara e feita uma vez por faixa.
    def map_plane(y, x1, x2, planeheight, zlight, lit)
      return if y >= @viewheight

      if @cachedheight[y] == planeheight
        distance = @cacheddistance[y]
        xstep = @cachedxstep[y]
        ystep = @cachedystep[y]
      else
        @cachedheight[y] = planeheight
        distance = @cacheddistance[y] = Compat.fixed_mul(planeheight, @yslope[y])
        xstep = @cachedxstep[y] = Compat.fixed_mul(distance, @basexscale)
        ystep = @cachedystep[y] = Compat.fixed_mul(distance, @baseyscale)
      end
      length = Compat.fixed_mul(distance, @distscale[x1])
      ang = (Compat.as_u32(@viewangle + @xtoviewangle[x1]) >> Defs::ANGLETOFINESHIFT) & Defs::FINEMASK
      sine = Tables.finesine
      u = (@viewx + Compat.fixed_mul(sine[(ang + Defs::FINEANGLES / 4) & Defs::FINEMASK], length)) & 0x3FFFFF
      v = (-@viewy - Compat.fixed_mul(sine[ang], length)) & 0x3FFFFF
      level = @fixedlevel
      if level.nil?
        index = distance >> Defs::LIGHTZSHIFT
        index = Defs::MAXLIGHTZ - 1 if index >= Defs::MAXLIGHTZ
        level = zlight[index]
      end
      # O flat ja iluminado fica guardado: uma leitura por pixel em vez de duas.
      flat = lit[level] || @res.light_flat(lit, level)
      fb = @fb
      count = x2 - x1 + 1
      if @detailshift.zero?
        dest = @ylookup[y] + @columnofs[x1]
        while count.positive?
          fb.setbyte(dest, flat.getbyte(((u >> 16) & 63) | ((v >> 10) & 0x0FC0)))
          dest += 1
          u += xstep
          v += ystep
          count -= 1
        end
      else
        dest = @ylookup[y] + @columnofs[x1 << 1]
        while count.positive?
          val = flat.getbyte(((u >> 16) & 63) | ((v >> 10) & 0x0FC0))
          fb.setbyte(dest, val)
          fb.setbyte(dest + 1, val)
          dest += 2
          u += xstep
          v += ystep
          count -= 1
        end
      end
    end
  end
end
