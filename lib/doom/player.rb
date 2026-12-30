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
# Andar, atirar e morrer. Ctrl dispara. As teclas 1 a 7 trocam a arma.

module Doom
  FORWARDMOVE = [0x19, 0x32].freeze
  SIDEMOVE = [0x18, 0x28].freeze
  ANGLETURN = [640, 1280, 320].freeze

  class Ticcmd
    attr_accessor :forwardmove, :sidemove, :angleturn, :buttons

    def initialize
      @forwardmove = @sidemove = @angleturn = @buttons = 0
    end
  end

  class Mobj
    attr_accessor :x, :y, :z, :angle, :momx, :momy, :momz, :radius, :height,
                  :floorz, :ceilingz, :flags, :health, :player,
                  :sprite, :frame, :type, :doomednum, :alive,
                  :tmx, :tmy, :tmx_test, :tmy_test, :bnext, :bprev, :bindex, :blocklinked, :reactiontime,
                  :lastlook, :target, :movedir, :movecount, :threshold, :tics, :istate,
                  :damage, :tracer, :spawnpoint, :easy_skip, :info, :subsector

    def initialize
      @x = @y = @z = @angle = 0
      @momx = @momy = @momz = 0
      @radius = Defs::PLAYER_RADIUS
      @height = Defs::PLAYER_HEIGHT
      @floorz = @ceilingz = 0
      @flags = Defs::MF_SOLID | Defs::MF_SHOOTABLE | Defs::MF_PICKUP | Defs::MF_DROPOFF
      @health = 100
      @player = nil
      @sprite = ''
      @frame = 0
      @type = 0
      @doomednum = -1
      @alive = true
      @reactiontime = 0
      @lastlook = 0
      @target = nil
      @movedir = 0 # DI_EAST; vanilla/Harbour/PHP default (not DI_NODIR)
      @movecount = 0
      @threshold = 0
      @tics = -1
      @istate = 0
      @damage = 0
      @tracer = nil
      @spawnpoint = nil
      @easy_skip = false
      @info = nil
      @tmx = @tmy = 0
      @bnext = @bprev = nil
      @bindex = -1
      @blocklinked = false
      @subsector = nil
      @tmx_test = 0
      @tmy_test = 0
    end
  end

  class Player
    attr_accessor :mo, :cmd, :viewz, :viewheight, :deltaviewheight, :bob, :health,
                  :cards, :message, :usedown, :playerstate, :secretcount, :didsecret,
                  :ammo, :maxammo, :weaponowned, :pendingweapon, :readyweapon,
                  :attackdown, :damagecount, :bonuscount, :attacker, :extralight,
                  :fixedcolormap, :refire, :killcount, :armorpoints, :armortype,
                  :cheats, :powers, :itemcount, :message_tics, :psprite_y, :psprite_sy, :psprite_state,
                  :psprite_tics, :psprite_step, :psprite_body, :psprite_flash, :flash_tics,
                  :tmx, :tmy

    def initialize
      @mo = nil
      @cmd = Ticcmd.new
      @viewz = 0
      @viewheight = Defs::VIEWHEIGHT
      @deltaviewheight = 0
      @bob = 0
      @health = 100
      @cards = [false] * 6
      @message = ''
      @usedown = false
      @playerstate = Defs::PST_LIVE
      @secretcount = 0
      @didsecret = false
      @ammo = [50, 0, 0, 0]
      @maxammo = [200, 50, 300, 50]
      @weaponowned = [true, true] + [false] * 7
      @pendingweapon = Defs::WP_NOCHANGE
      @readyweapon = Defs::WP_PISTOL
      @attackdown = false
      @damagecount = 0
      @bonuscount = 0
      @attacker = nil
      @extralight = 0
      @fixedcolormap = 0
      @refire = 0
      @killcount = 0
      @armorpoints = 0
      @armortype = 0
      @cheats = 0
      @powers = [0] * 6
      @itemcount = 0
      @message_tics = 0
      @psprite_y = 32
      @psprite_sy = 128 * Defs::FRACUNIT
      @psprite_state = 'up'
      @psprite_tics = 0
      @psprite_step = 0
      @psprite_body = ''
      @psprite_flash = ''
      @flash_tics = 0
      @tmx = 0
      @tmy = 0
    end

    def set_message(text)
      @message = Deh.string(text.to_s)
      @message_tics = 4 * Defs::TICRATE
      puts @message unless @message.empty?
    end
  end

  module Actors
    module_function

    def spawn_player(world, start)
      x = start.x * Defs::FRACUNIT
      y = start.y * Defs::FRACUNIT
      sub = world.point_in_subsector(x, y)
      mo = Mobj.new
      mo.x = x
      mo.y = y
      mo.z = sub.sector.floorheight
      mo.angle = Compat.as_u32((start.angle / 45) * 0x20000000)
      mo.floorz = sub.sector.floorheight
      mo.ceilingz = sub.sector.ceilingheight
      player = Player.new
      player.mo = mo
      player.health = Deh.current.initial_health
      mo.health = player.health
      player.ammo = [Deh.current.initial_bullets, 0, 0, 0]
      player.maxammo = Deh.current.maxammo.dup
      player.viewz = mo.z + Defs::VIEWHEIGHT
      mo.type = Info::MT_PLAYER
      mo.doomednum = -1
      # Must set S_PLAY before mobj_thinker runs: istate 0 is S_NULL and would remove us.
      state = Info::MOBJINFO[Info::MT_PLAYER][Info::MI_SPAWNSTATE]
      st = Info::STATES[state]
      mo.istate = state
      mo.tics = st[2]
      mo.sprite = Info::SPRNAMES[st[0]]
      mo.frame = st[1]
      mo.lastlook = Rng.p_random % 4
      mo.player = player
      world.mobjs << mo
      Collision.set_thing_position(world, mo)
      player
    end

    def thrust(mo, angle, move)
      mo.momx += Compat.fixed_mul(move, Tables.fine_cos(angle))
      mo.momy += Compat.fixed_mul(move, Tables.fine_sin(angle))
    end

    def think(world, player, leveltime, game = nil)
      mo = player.mo
      cmd = player.cmd
      if (mo.flags & Defs::MF_JUSTATTACKED) != 0
        cmd.angleturn = 0
        cmd.forwardmove = 0xC800 / 512
        cmd.sidemove = 0
        mo.flags &= ~Defs::MF_JUSTATTACKED
      end
      if player.playerstate == Defs::PST_DEAD
        death_think(world, player, game, leveltime)
        return
      end

      Tables.init_tables
      # ≡ player.py:414-428: reactiontime consome o tic; XY/Z rodam em
      # mobj_thinker (tick_enemies), não aqui.
      if mo.reactiontime != 0
        mo.reactiontime -= 1
      else
        mo.angle = Compat.as_u32(mo.angle + (cmd.angleturn << 16))
        if mo.z <= mo.floorz
          thrust(mo, mo.angle, cmd.forwardmove * 2048) if cmd.forwardmove != 0
          thrust(mo, Compat.as_u32(mo.angle - Defs::ANG90), cmd.sidemove * 2048) if cmd.sidemove != 0
        end
        if (cmd.forwardmove != 0 || cmd.sidemove != 0) && mo.istate == Info::S_PLAY
          Thinker.set_mobj_state(mo, Info::S_PLAY_RUN1, world, game)
        end
      end
      calc_height(player, leveltime)
      special_sector(world, player, game, leveltime)
      # ≡ player.py:431-465: BT_SPECIAL clears other buttons; then weapon change; then use.
      if (cmd.buttons & Defs::BT_SPECIAL) != 0
        cmd.buttons = 0
      end
      if (cmd.buttons & Defs::BT_CHANGE) != 0
        # Fist↔chainsaw and shotgun↔SSG remaps (vanilla / demos). ≡ player.py:436-459
        neww = (cmd.buttons & Defs::BT_WEAPONMASK) >> Defs::BT_WEAPONSHIFT
        if neww == Defs::WP_FIST &&
           player.weaponowned[Defs::WP_CHAINSAW] &&
           !(player.readyweapon == Defs::WP_CHAINSAW && player.powers[Defs::PW_STRENGTH] != 0)
          neww = Defs::WP_CHAINSAW
        end
        wad = game&.wad
        commercial = !wad.nil? && wad.check_num_for_name('MAP01') >= 0
        shareware = !commercial && !wad.nil? && wad.check_num_for_name('E2M1') < 0
        if commercial &&
           neww == Defs::WP_SHOTGUN &&
           player.weaponowned[Defs::WP_SUPERSHOTGUN] &&
           player.readyweapon != Defs::WP_SUPERSHOTGUN
          neww = Defs::WP_SUPERSHOTGUN
        end
        if player.weaponowned[neww] &&
           neww != player.readyweapon &&
           neww >= 0 && neww <= Defs::WP_SUPERSHOTGUN &&
           ((neww != Defs::WP_PLASMA && neww != Defs::WP_BFG) || !shareware)
          player.pendingweapon = neww
        end
      end
      if (cmd.buttons & Defs::BT_USE) != 0
        unless player.usedown
          Collision.use_lines(world, player)
          player.usedown = true
        end
      else
        player.usedown = false
      end
      weapon_think(player, game) if game
      tick_powers(player)
    end

    def death_think(world, player, game, leveltime)
      mo = player.mo
      cmd = player.cmd
      player.viewheight -= Defs::FRACUNIT if player.viewheight > 6 * Defs::FRACUNIT
      player.viewheight = 6 * Defs::FRACUNIT if player.viewheight < 6 * Defs::FRACUNIT
      player.deltaviewheight = 0
      # XY/Z rodam em mobj_thinker (tick_enemies), não aqui (≡ player.py:380).
      calc_height(player, leveltime)
      if player.attacker && !player.attacker.equal?(mo)
        angle = Collision.angle_to(mo.x, mo.y, player.attacker.x, player.attacker.y)
        delta = Compat.as_u32(angle - mo.angle)
        # ≡ player.py:386: ANG90/18 e divisao float; as somas truncam para zero.
        ang5 = Defs::ANG90 / 18.0
        if delta < ang5 || delta > Compat.as_u32((-ang5).to_i)
          mo.angle = angle
          player.damagecount -= 1 if player.damagecount != 0
        elsif delta < Compat.as_u32(Defs::ANG180)
          mo.angle = Compat.as_u32((mo.angle + ang5).to_i)
        else
          mo.angle = Compat.as_u32((mo.angle - ang5).to_i)
        end
      elsif player.damagecount != 0
        player.damagecount -= 1
      end
      weapon_think(player, game) if game
      player.playerstate = Defs::PST_REBORN if (cmd.buttons & Defs::BT_USE) != 0
    end

    def tick_powers(player)
      player.powers[Defs::PW_STRENGTH] += 1 if player.powers[Defs::PW_STRENGTH] != 0
      if player.powers[Defs::PW_INVULNERABILITY] != 0
        player.powers[Defs::PW_INVULNERABILITY] -= 1
      end
      if player.powers[Defs::PW_INVISIBILITY] != 0
        player.powers[Defs::PW_INVISIBILITY] -= 1
        player.mo.flags &= ~Defs::MF_SHADOW if player.powers[Defs::PW_INVISIBILITY].zero? && player.mo
      end
      player.powers[Defs::PW_INFRARED] -= 1 if player.powers[Defs::PW_INFRARED] != 0
      player.powers[Defs::PW_IRONFEET] -= 1 if player.powers[Defs::PW_IRONFEET] != 0
      inv = player.powers[Defs::PW_INVULNERABILITY]
      ir = player.powers[Defs::PW_INFRARED]
      if inv != 0
        player.fixedcolormap = inv > 4 * 32 || (inv & 8) != 0 ? Defs::INVERSECOLORMAP : 0
      elsif ir != 0
        player.fixedcolormap = ir > 4 * 32 || (ir & 8) != 0 ? 1 : 0
      else
        player.fixedcolormap = 0
      end
      player.damagecount -= 1 if player.damagecount != 0
      player.bonuscount -= 1 if player.bonuscount != 0
      if player.message_tics != 0
        player.message_tics -= 1
        player.message = '' if player.message_tics <= 0
      end
    end

    def give_power(player, power)
      if power == Defs::PW_INVULNERABILITY
        player.powers[power] = Defs::INVULNTICS
        return true
      end
      if power == Defs::PW_INVISIBILITY
        player.powers[power] = Defs::INVISTICS
        player.mo.flags |= Defs::MF_SHADOW if player.mo
        return true
      end
      if power == Defs::PW_INFRARED
        player.powers[power] = Defs::INFRATICS
        return true
      end
      if power == Defs::PW_IRONFEET
        player.powers[power] = Defs::IRONTICS
        return true
      end
      if power == Defs::PW_STRENGTH
        if player.health < Defs::MAXHEALTH
          player.health = [Defs::MAXHEALTH, player.health + 100].min
          player.mo.health = player.health if player.mo
        end
        player.powers[power] = 1
        return true
      end
      return false if player.powers[power] != 0

      player.powers[power] = 1
      true
    end

    def special_sector(world, player, game, leveltime)
      mo = player.mo
      return if mo.nil?

      # Harbour: sector := player:mo:subsector:sector (not a fresh point query).
      sub = mo.subsector || world.point_in_subsector(mo.x, mo.y)
      sector = sub.sector
      return if mo.z != sector.floorheight || sector.special.zero?

      spec = sector.special
      if spec == 9
         player.secretcount += 1
         sector.special = 0
         return
      end
      if spec == 11
         player.cheats &= ~Defs::CF_GODMODE
         if (leveltime & 0x1F).zero?
            game.damage_mobj(mo, nil, 20)
         end
         if player.health <= 10 && game.specials
            game.specials.exit_requested = true
         end
         return
      end
      return unless [5, 7, 4, 16].include?(spec)

      # CASE 4/16: ironfeet==0 .OR. P_Random()<5 (P_Random only when suit is on).
      if [4, 16].include?(spec)
         if player.powers[Defs::PW_IRONFEET] != 0 && Rng.p_random >= 5
            return
         end
      elsif player.powers[Defs::PW_IRONFEET] != 0
         return
      end

      if (leveltime & 0x1F).zero?
         damage = spec == 7 ? 5 : (spec == 5 ? 10 : 20)
         game.damage_mobj(mo, nil, damage)
      end
    end

    def trunc2(n)
      n = Compat.as_i32(n)
      n.negative? ? -((-n) / 2) : n / 2
    end

    def xy_movement(world, mo, game = nil)
      return if mo.momx.zero? && mo.momy.zero?

      mo.momx = Defs::MAXMOVE if mo.momx > Defs::MAXMOVE
      mo.momx = -Defs::MAXMOVE if mo.momx < -Defs::MAXMOVE
      mo.momy = Defs::MAXMOVE if mo.momy > Defs::MAXMOVE
      mo.momy = -Defs::MAXMOVE if mo.momy < -Defs::MAXMOVE
      xmove = mo.momx
      ymove = mo.momy
      half = Defs::MAXMOVE / 2
      while !xmove.zero? || !ymove.zero?
        if xmove > half || ymove > half
          ptryx = mo.x + trunc2(xmove)
          ptryy = mo.y + trunc2(ymove)
          xmove = trunc2(xmove)
          ymove = trunc2(ymove)
        else
          ptryx = mo.x + xmove
          ptryy = mo.y + ymove
          xmove = 0
          ymove = 0
        end
        if (mo.flags & Defs::MF_NOCLIP) != 0
          Collision.unset_thing_position(world, mo)
          mo.x = ptryx
          mo.y = ptryy
          Collision.set_thing_position(world, mo)
          next
        end
        next if Collision.try_move(world, mo, ptryx, ptryy, game)

        if mo.player
          Collision.slide_move(world, mo, mo.momx, mo.momy, game)
        else
          mo.momx = 0
          mo.momy = 0
        end
      end
      return if mo.z > mo.floorz

      player = mo.player
      stopped = -Defs::STOPSPEED < mo.momx && mo.momx < Defs::STOPSPEED &&
                -Defs::STOPSPEED < mo.momy && mo.momy < Defs::STOPSPEED
      if player && stopped && player.cmd.forwardmove.zero? && player.cmd.sidemove.zero?
        mo.momx = 0
        mo.momy = 0
      else
        mo.momx = Compat.fixed_mul(mo.momx, Defs::FRICTION)
        mo.momy = Compat.fixed_mul(mo.momy, Defs::FRICTION)
      end
    end

    def z_movement(mo)
      player = mo.player
      if player && mo.z < mo.floorz
        player.viewheight -= mo.floorz - mo.z
        player.deltaviewheight = Compat.shar(Defs::VIEWHEIGHT - player.viewheight, 3)
      end
      mo.z += mo.momz
      if mo.z <= mo.floorz
        if mo.momz.negative?
          player.deltaviewheight = Compat.shar(mo.momz, 3) if player && mo.momz < -Defs::GRAVITY * 8
          mo.momz = 0
        end
        mo.z = mo.floorz
      elsif (mo.flags & Defs::MF_NOGRAVITY).zero?
        mo.momz = mo.momz.zero? ? -Defs::GRAVITY * 2 : mo.momz - Defs::GRAVITY
      end
      return unless mo.z + mo.height > mo.ceilingz

      mo.momz = 0 if mo.momz.positive?
      mo.z = mo.ceilingz - mo.height
    end

    def calc_height(player, leveltime)
      mo = player.mo
      player.bob = (Compat.fixed_mul(mo.momx, mo.momx) + Compat.fixed_mul(mo.momy, mo.momy)) / 4
      player.bob = Defs::MAXBOB if player.bob > Defs::MAXBOB
      unless mo.z <= mo.floorz
        player.viewz = mo.z + player.viewheight
        player.viewz = mo.ceilingz - 4 * Defs::FRACUNIT if player.viewz > mo.ceilingz - 4 * Defs::FRACUNIT
        return
      end
      angle = ((Defs::FINEANGLES / 20) * leveltime) & Defs::FINEMASK
      bob = Compat.fixed_mul(player.bob / 2, Tables.finesine[angle] || 0)
      # ≡ player.py:304-314: viewheight/bob só andam com o jogador vivo.
      if player.playerstate == Defs::PST_LIVE
        player.viewheight += player.deltaviewheight
        if player.viewheight > Defs::VIEWHEIGHT
          player.viewheight = Defs::VIEWHEIGHT
          player.deltaviewheight = 0
        end
        if player.viewheight < Defs::VIEWHEIGHT / 2
          player.viewheight = Defs::VIEWHEIGHT / 2
          player.deltaviewheight = 1 if player.deltaviewheight <= 0
        end
        # ≡ player.py:313-314: FRACUNIT // 4 or 1 (em Python, 0 or 1 == 1).
        player.deltaviewheight += Defs::FRACUNIT / 4 if player.deltaviewheight != 0
      end
      player.viewz = mo.z + player.viewheight + bob
      # ≡ player.py:316: clamp ao teto só quando no chão.
      player.viewz = mo.ceilingz - 4 * Defs::FRACUNIT if player.viewz > mo.ceilingz - 4 * Defs::FRACUNIT
    end

    WEAPON_AMMO = {
      Defs::WP_PISTOL => Defs::AM_CLIP,
      Defs::WP_SHOTGUN => Defs::AM_SHELL,
      Defs::WP_SUPERSHOTGUN => Defs::AM_SHELL,
      Defs::WP_CHAINGUN => Defs::AM_CLIP,
      Defs::WP_MISSILE => Defs::AM_MISL,
      Defs::WP_PLASMA => Defs::AM_CELL,
      Defs::WP_BFG => Defs::AM_CELL
    }.freeze
    WEAPON_PATCH = {
      Defs::WP_FIST => 'PUNGA0',
      Defs::WP_PISTOL => 'PISGA0',
      Defs::WP_SHOTGUN => 'SHTGA0',
      Defs::WP_CHAINGUN => 'CHGGA0',
      Defs::WP_MISSILE => 'MISGA0',
      Defs::WP_PLASMA => 'PLSGA0',
      Defs::WP_BFG => 'BFGGA0',
      Defs::WP_CHAINSAW => 'SAWGC0',
      Defs::WP_SUPERSHOTGUN => 'SHT2A0'
    }.freeze
    WEAPON_FIRE_BODY = {
      Defs::WP_FIST => 'PUNGC0',
      Defs::WP_PISTOL => 'PISGB0',
      Defs::WP_SHOTGUN => 'SHTGA0',
      Defs::WP_CHAINGUN => 'CHGGB0',
      Defs::WP_MISSILE => 'MISGB0',
      Defs::WP_PLASMA => 'PLSGA0',
      Defs::WP_BFG => 'BFGGB0',
      Defs::WP_CHAINSAW => 'SAWGA0',
      Defs::WP_SUPERSHOTGUN => 'SHT2A0'
    }.freeze
    WEAPON_ATK = {
      # ≡ player.py:557-623. step[6]: true = A_ReFire; 'checkreload' = A_CheckReload.
      Defs::WP_FIST => [
        ['PUNGB0', 4, false, '', 0, 0],
        ['PUNGC0', 4, true, '', 0, 0],
        ['PUNGD0', 5, false, '', 0, 0],
        ['PUNGC0', 4, false, '', 0, 0],
        ['PUNGB0', 5, false, '', 0, 0, true]
      ],
      Defs::WP_PISTOL => [
        ['PISGA0', 4, false, '', 0, 0],
        ['PISGB0', 6, true, 'PISFA0', 7, 1],
        ['PISGC0', 4, false, '', 0, 0],
        ['PISGB0', 5, false, '', 0, 0, true]
      ],
      Defs::WP_SHOTGUN => [
        ['SHTGA0', 3, false, '', 0, 0],
        ['SHTGA0', 7, true, 'SHTFA0', 7, 1],
        ['SHTGB0', 5, false, '', 0, 0],
        ['SHTGC0', 5, false, '', 0, 0],
        ['SHTGD0', 4, false, '', 0, 0],
        ['SHTGC0', 5, false, '', 0, 0],
        ['SHTGB0', 5, false, '', 0, 0],
        ['SHTGA0', 3, false, '', 0, 0],
        ['SHTGA0', 7, false, '', 0, 0, true]
      ],
      # ≡ player.py:583-587: S_CHAIN3 ReFire com tics 0.
      Defs::WP_CHAINGUN => [
        ['CHGGA0', 4, true, 'CHGFA0', 5, 1],
        ['CHGGB0', 4, true, 'CHGFB0', 5, 2],
        ['CHGGA0', 0, false, '', 0, 0, true]
      ],
      # ≡ player.py:589-593: S_MISSILE1 flash 3 tics, S_MISSILE3 ReFire 0.
      Defs::WP_MISSILE => [
        ['MISGB0', 8, false, 'MISFA0', 3, 1],
        ['MISGB0', 12, true, '', 0, 2],
        ['MISGA0', 0, false, '', 0, 0, true]
      ],
      Defs::WP_PLASMA => [
        ['PLSGA0', 3, true, 'PLSFA0', 4, 1],
        ['PLSGB0', 20, false, '', 0, 0, true]
      ],
      Defs::WP_BFG => [
        ['BFGGA0', 20, false, '', 0, 0],
        ['BFGGB0', 10, false, 'BFGFA0', 11, 1],
        ['BFGGB0', 10, true, '', 0, 2],
        ['BFGGB0', 20, false, '', 0, 0, true]
      ],
      Defs::WP_CHAINSAW => [
        ['SAWGA0', 4, true, '', 0, 0],
        ['SAWGB0', 4, true, '', 0, 0]
      ],
      # ≡ player.py:611-622: S_DSGUN4 = A_CheckReload; S_DSGUN9/10 = A_ReFire.
      Defs::WP_SUPERSHOTGUN => [
        ['SHT2A0', 3, false, '', 0, 0],
        ['SHT2A0', 7, true, 'SHT2I0', 9, 1],
        ['SHT2B0', 7, false, '', 0, 0],
        ['SHT2C0', 7, false, '', 0, 0, 'checkreload'],
        ['SHT2D0', 7, false, '', 0, 0],
        ['SHT2E0', 7, false, '', 0, 0],
        ['SHT2F0', 7, false, '', 0, 0],
        ['SHT2G0', 6, false, '', 0, 0],
        ['SHT2H0', 6, false, '', 0, 0, true],
        ['SHT2A0', 5, false, '', 0, 0, true]
      ]
    }.freeze
    WEAPON_READY = {
      Defs::WP_CHAINSAW => [['SAWGC0', 4, 'sawidl'], ['SAWGD0', 4, '']]
    }.freeze
    WEAPONTOP = 32 * Defs::FRACUNIT
    WEAPONBOTTOM = 128 * Defs::FRACUNIT
    LOWERSPEED = 6 * Defs::FRACUNIT
    RAISESPEED = 6 * Defs::FRACUNIT

    def weapon_patch(player)
      return player.psprite_body unless player.psprite_body.empty?
      if player.psprite_state == 'atk' || player.psprite_state == 'fire'
        return WEAPON_FIRE_BODY[player.readyweapon] || WEAPON_PATCH[player.readyweapon] || 'PISGA0'
      end

      WEAPON_PATCH[player.readyweapon] || 'PISGA0'
    end

    # ≡ player.py:878-886: BFG usa cells do deh, SSG gasta 2 cartuchos, o resto 1.
    def ammo_needed(weapon)
      return Deh.current.bfg_cells_per_shot if weapon == Defs::WP_BFG
      return 2 if weapon == Defs::WP_SUPERSHOTGUN

      1
    end

    def weapon_think(player, game)
      if player.playerstate == Defs::PST_DEAD || player.health <= 0
        lower_weapon(player, game)
        return
      end
      firing = (player.cmd.buttons & Defs::BT_ATTACK) != 0
      # ≡ player.py:672-674: can_fire e so a comparacao direta; o fallback de arma
      # fica em _select_fallback, chamado mais abaixo (player.py:699-702).
      ammo_type = WEAPON_AMMO[player.readyweapon]
      need = ammo_needed(player.readyweapon)
      can_fire = ammo_type.nil? || player.ammo[ammo_type] >= need
      if player.flash_tics.positive?
        player.flash_tics -= 1
        if player.flash_tics <= 0
          player.psprite_flash = ''
          player.extralight = 0
        end
      end
      player.psprite_state = 'atk' if player.psprite_state == 'fire'
      if player.psprite_state == 'atk'
        player.attackdown = true if firing
        player.psprite_tics -= 1 if player.psprite_tics.positive?
        return if player.psprite_tics.positive?

        player.psprite_step += 1
        enter_atk_step(player, game, ammo_type, firing, can_fire)
        return
      end
      # ≡ player.py:693-698: A_Raise ignora pending; so A_WeaponReady inicia o lower.
      if player.psprite_state == 'up'
        raise_weapon(player, game)
        return
      end
      if player.pendingweapon != Defs::WP_NOCHANGE || player.psprite_state == 'down'
        lower_weapon(player, game)
        return
      end
      # ≡ player.py:699-702: sem muniacao, troca para a arma de reserva e abaixa.
      if firing && !can_fire
        select_fallback(player, game)
        lower_weapon(player, game)
        return
      end
      if firing && can_fire
        ready_gate = !player.attackdown || ![Defs::WP_MISSILE, Defs::WP_BFG].include?(player.readyweapon)
        if ready_gate
          player.psprite_state = 'atk'
          player.psprite_step = 0
          # ≡ player.py:708-709: P_FireWeapon mantem psp->sy (com bob); nao snapa.
          player.attackdown = true
          enter_atk_step(player, game, ammo_type, firing, can_fire)
          return
        end
      end
      unless player.psprite_state == 'ready'
        start_ready(player, game)
        weapon_ready_bob(player, game)
        unless firing
          player.attackdown = false
          player.refire = 0
        end
        return
      end
      tick_ready(player, game)
      # ≡ player.py:720+: A_WeaponReady faz bob em psp->sy para o A_Lower comecar do topo.
      weapon_ready_bob(player, game)
      return if firing

      player.attackdown = false
      player.refire = 0
    end

    # ≡ player.py:656-663: A_WeaponReady faz bob em psp->sy.
    def weapon_ready_bob(player, game)
      lt = game&.leveltime || 0
      angle = (128 * lt) & Defs::FINEMASK
      angle &= Defs::FINEANGLES / 2 - 1
      player.psprite_sy = WEAPONTOP + Compat.fixed_mul(player.bob || 0, Tables.finesine[angle])
    end

    # ≡ player.py:_select_fallback: troca para a primeira arma com muniacao.
    def select_fallback(player, game)
      wad = game&.wad
      commercial = !wad.nil? && wad.check_num_for_name('MAP01') >= 0
      shareware = !commercial && !wad.nil? && wad.check_num_for_name('E2M1') < 0
      if player.weaponowned[Defs::WP_PLASMA] && player.ammo[Defs::AM_CELL] != 0 && !shareware
        player.pendingweapon = Defs::WP_PLASMA
      elsif player.weaponowned[Defs::WP_SUPERSHOTGUN] && player.ammo[Defs::AM_SHELL] > 2 && commercial
        player.pendingweapon = Defs::WP_SUPERSHOTGUN
      elsif player.weaponowned[Defs::WP_CHAINGUN] && player.ammo[Defs::AM_CLIP] != 0
        player.pendingweapon = Defs::WP_CHAINGUN
      elsif player.weaponowned[Defs::WP_SHOTGUN] && player.ammo[Defs::AM_SHELL] != 0
        player.pendingweapon = Defs::WP_SHOTGUN
      elsif player.ammo[Defs::AM_CLIP] != 0
        player.pendingweapon = Defs::WP_PISTOL
      elsif player.weaponowned[Defs::WP_CHAINSAW]
        player.pendingweapon = Defs::WP_CHAINSAW
      elsif player.weaponowned[Defs::WP_MISSILE] && player.ammo[Defs::AM_MISL] != 0
        player.pendingweapon = Defs::WP_MISSILE
      elsif player.weaponowned[Defs::WP_BFG] && player.ammo[Defs::AM_CELL] > 40 && !shareware
        player.pendingweapon = Defs::WP_BFG
      else
        player.pendingweapon = Defs::WP_FIST
      end
    end

    def lower_weapon(player, game)
      player.psprite_state = 'down'
      player.psprite_body = WEAPON_PATCH[player.readyweapon] || 'PISGA0' if player.psprite_body.empty?
      player.psprite_sy += LOWERSPEED
      return if player.psprite_sy < WEAPONBOTTOM

      player.psprite_sy = WEAPONBOTTOM
      return if player.playerstate == Defs::PST_DEAD || player.health <= 0

      if player.pendingweapon != Defs::WP_NOCHANGE
        player.readyweapon = player.pendingweapon
        player.pendingweapon = Defs::WP_NOCHANGE
      end
      game.start_sound('sawup') if player.readyweapon == Defs::WP_CHAINSAW
      player.psprite_state = 'up'
      player.psprite_body = WEAPON_PATCH[player.readyweapon] || 'PISGA0'
      # ≡ player.py:745-746: A_Lower chama P_BringUpWeapon, que roda A_Raise no mesmo tic.
      raise_weapon(player, game)
    end

    def raise_weapon(player, game)
      player.psprite_sy -= RAISESPEED
      player.psprite_body = WEAPON_PATCH[player.readyweapon] || 'PISGA0' if player.psprite_body.empty?
      return if player.psprite_sy > WEAPONTOP

      player.psprite_sy = WEAPONTOP
      # ≡ player.py:758-781: A_Raise → P_SetPsprite(readystate) → A_WeaponReady no mesmo tic.
      if player.pendingweapon != Defs::WP_NOCHANGE || player.health <= 0
        lower_weapon(player, game)
        return
      end
      start_ready(player, game)
      firing = (player.cmd.buttons & Defs::BT_ATTACK) != 0
      ammo_type = WEAPON_AMMO[player.readyweapon]
      can_fire = ammo_type.nil? || player.ammo[ammo_type] >= ammo_needed(player.readyweapon)
      if firing && !can_fire
        select_fallback(player, game)
        lower_weapon(player, game)
        return
      end
      if firing && can_fire && (!player.attackdown || ![Defs::WP_MISSILE, Defs::WP_BFG].include?(player.readyweapon))
        player.psprite_state = 'atk'
        player.psprite_step = 0
        player.attackdown = true
        enter_atk_step(player, game, ammo_type, firing, can_fire)
        return
      end
      weapon_ready_bob(player, game)
      unless firing
        player.attackdown = false
        player.refire = 0
      end
    end

    def start_ready(player, game)
      player.psprite_state = 'ready'
      player.psprite_step = 0
      seq = WEAPON_READY[player.readyweapon]
      unless seq
        player.psprite_body = WEAPON_PATCH[player.readyweapon] || 'PISGA0'
        player.psprite_tics = 0
        return
      end
      body, tics, sfx = seq[0]
      player.psprite_body = body
      player.psprite_tics = tics
      game.start_sound(sfx) unless sfx.empty?
    end

    def tick_ready(player, game)
      seq = WEAPON_READY[player.readyweapon]
      unless seq
        player.psprite_body = WEAPON_PATCH[player.readyweapon] || 'PISGA0'
        return
      end
      if player.psprite_tics.positive?
        player.psprite_tics -= 1
        return if player.psprite_tics.positive?

        player.psprite_step = (player.psprite_step + 1) % seq.length
      end
      body, tics, sfx = seq[player.psprite_step]
      player.psprite_body = body
      player.psprite_tics = tics
      game.start_sound(sfx) unless sfx.empty?
    end

    def enter_atk_step(player, game, ammo_type, firing, can_fire)
      seq = WEAPON_ATK[player.readyweapon] || WEAPON_ATK[Defs::WP_PISTOL]
      loop do
        if player.psprite_step >= seq.length
          # ≡ player.py:821-837.
          if player.pendingweapon != Defs::WP_NOCHANGE
            lower_weapon(player, game)
            return
          end
          if firing && !can_fire
            select_fallback(player, game)
            lower_weapon(player, game)
            return
          end
          if firing && can_fire && player.pendingweapon == Defs::WP_NOCHANGE
            player.psprite_step = 0
            next
          end
          start_ready(player, game)
          unless firing
            player.attackdown = false
            player.refire = 0
          end
          return
        end
        Enemy.noise_alert(game.world, player.mo, game) if player.psprite_step.zero? && player.mo
        step = seq[player.psprite_step]
        body, tics, do_fire, flash, flash_tics, light = step[0], step[1], step[2], step[3], step[4], step[5]
        action = step[6]
        # ≡ player.py:843-863: A_CheckReload e A_ReFire sao ramos separados.
        if action == 'checkreload'
          unless can_fire
            select_fallback(player, game)
            lower_weapon(player, game)
            return
          end
        elsif action
          if firing && player.pendingweapon == Defs::WP_NOCHANGE && player.health.positive?
            player.refire += 1
            if can_fire
              player.psprite_step = 0
              next
            end
            select_fallback(player, game)
            lower_weapon(player, game)
            return
          end
          player.refire = 0
          unless can_fire
            select_fallback(player, game)
            lower_weapon(player, game)
            return
          end
        end
        player.psprite_body = body
        player.psprite_tics = tics
        if flash_tics != 0
          player.psprite_flash = flash
          player.flash_tics = flash_tics
        end
        player.extralight = light if light != 0
        do_shot(player, game, ammo_type) if do_fire
        return if tics.positive?

        player.psprite_step += 1
      end
    end

    # ≡ player.py:889-900: P_GunShot nao faz P_BulletSlope; rele o global a cada pellet.
    def gun_shot(player, game, accurate, slope = nil)
      mo = player.mo
      damage = 5 * ((Rng.p_random % 3) + 1)
      angle = mo.angle
      angle = Compat.as_u32(angle + (Rng.p_random - Rng.p_random) * 262_144) unless accurate
      aim = slope.nil? ? Collision.get_bulletslope : slope
      Collision.line_attack(game.world, mo, damage, game, Defs::MISSILERANGE, angle, aim)
    end

    def do_shot(player, game, ammo_type)
      need = ammo_needed(player.readyweapon)
      if ammo_type
        return if player.ammo[ammo_type] < need

        player.ammo[ammo_type] -= need
      end
      mo = player.mo
      weapon = player.readyweapon
      if mo && [Defs::WP_MISSILE, Defs::WP_PLASMA, Defs::WP_BFG].include?(weapon)
        if weapon == Defs::WP_PLASMA
          player.psprite_flash = (Rng.p_random & 1) != 0 ? 'PLSFB0' : 'PLSFA0'
          player.flash_tics = 4
        end
        if weapon == Defs::WP_MISSILE
          Enemy.spawn_player_missile(game.world, mo, 'MISL', 20 * Defs::FRACUNIT, 20, 'rocket', game)
          game.start_sound('rlaunc')
        elsif weapon == Defs::WP_PLASMA
          Enemy.spawn_player_missile(game.world, mo, 'PLSS', 25 * Defs::FRACUNIT, 5, 'plasma', game)
          game.start_sound('plasma')
        else
          Enemy.spawn_player_missile(game.world, mo, 'BFS1', 25 * Defs::FRACUNIT, 100, 'bfg', game)
          game.start_sound('bfg')
        end
        # ≡ player.py:927-929: refire so no A_ReFire, nao aqui.
        player.attackdown = true
        Enemy.noise_alert(game.world, mo, game)
        return
      end
      if mo && weapon == Defs::WP_FIST
        damage = ((Rng.p_random % 10) + 1) * 2
        damage *= 10 if player.powers[Defs::PW_STRENGTH] != 0
        angle = Compat.as_u32(mo.angle + (Rng.p_random - Rng.p_random) * 262_144)
        hit = Collision.line_attack(game.world, mo, damage, game, Defs::MELEERANGE, angle)
        game.start_sound('punch') if hit
      elsif mo && weapon == Defs::WP_CHAINSAW
        damage = 2 * ((Rng.p_random % 10) + 1)
        angle = Compat.as_u32(mo.angle + (Rng.p_random - Rng.p_random) * 262_144)
        hit = Collision.line_attack(game.world, mo, damage, game, Defs::MELEERANGE + 1, angle)
        game.start_sound(hit ? 'sawhit' : 'sawful')
      elsif mo && weapon == Defs::WP_SHOTGUN
        # ≡ player.py:944-950: um P_BulletSlope, depois 7x P_GunShot lendo o global.
        game.start_sound('shotgn')
        Collision.bullet_slope(game.world, mo)
        7.times { gun_shot(player, game, false) }
      elsif mo && weapon == Defs::WP_SUPERSHOTGUN
        game.start_sound('dshtgn')
        Collision.bullet_slope(game.world, mo)
        20.times do
          damage = 5 * ((Rng.p_random % 3) + 1)
          angle = Compat.as_u32(mo.angle + (Rng.p_random - Rng.p_random) * 524_288)
          pellet = Collision.get_bulletslope + (Rng.p_random - Rng.p_random) * 32
          Collision.line_attack(game.world, mo, damage, game, Defs::MISSILERANGE, angle, pellet)
        end
      elsif mo
        game.start_sound('pistol')
        Collision.bullet_slope(game.world, mo)
        gun_shot(player, game, player.refire.zero?)
      end
      # ≡ player.py:964-967: refire so no A_ReFire, nao aqui.
      player.attackdown = true
      Enemy.noise_alert(game.world, mo, game) if mo
    end
  end
end
