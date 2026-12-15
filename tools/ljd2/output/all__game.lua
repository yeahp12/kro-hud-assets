-- chunkname: @./all/game.lua

local log = require("klua.log"):new("game")
local km = require("klua.macros")
local signal = require("hump.signal")
local V = require("hump.vector-light")
local U = require("utils")
local RU = require("render_utils")
local I = require("klove.image_db")
local E = require("entity_db")
local F = require("klove.font_db")
local P = require("path_db")
local S = require("sound_db")
local SU = require("screen_utils")
local GR = require("grid_db")
local GS = require("game_settings")
local UP = require("upgrades")
local AC = require("achievements")
local PS = require("platform_services")
local simulation = require("simulation")
local game_gui = require("game_gui")
local G = love.graphics
local bit = require("bit")

require("constants")

game = {}
game.required_textures = {
	"go_decals",
	"go_enemies_common",
	"go_towers"
}
game.ref_h = REF_H
game.ref_w = REF_W
game.ref_res = TEXTURE_SIZE_ALIAS.ipad
game.required_sounds = KR_GAME == "kr3" and {
	"common",
	"ElvesTowerTaunts",
	"ElvesCommonSounds"
} or {
	"common"
}
game.simulation_systems = {
	"level",
	"wave_spawn",
	"mod_lifecycle",
	"main_script",
	"timed",
	"tween",
	"health",
	"count_groups",
	"hero_xp_tracking",
	"pops",
	"goal_line",
	"tower_upgrade",
	"game_upgrades",
	"texts",
	"particle_system",
	"render",
	"sound_events",
	"seen_tracker"
}

function game:init(screen_w, screen_h, done_callback)
	self.screen_w = screen_w
	self.screen_h = screen_h
	self.done_callback = done_callback

	local aspect = screen_w / screen_h

	if aspect < MIN_SCREEN_ASPECT then
		self.game_scale = screen_w / MIN_SCREEN_ASPECT / self.ref_h
	else
		self.game_scale = screen_h / self.ref_h
	end

	self.game_ref_origin = V.v((screen_w - self.ref_w * self.game_scale) / 2, (screen_h - self.ref_h * self.game_scale) / 2)

	local panext = self.store.level.pan_extension
	local visible_h = REF_H
	local visible_w = math.ceil(self.screen_w * self.ref_h / self.screen_h)

	visible_w = km.clamp(REF_H * 4 / 3, REF_H * 16 / 9, visible_w)

	local v_left = (self.ref_w - visible_w) / 2
	local v_right = self.ref_w + (visible_w - self.ref_w) / 2
	local v_top = (panext and panext.top or 0) + visible_h
	local v_bottom = panext and panext.bottom or 0

	self.store.visible_coords = {
		top = v_top,
		left = v_left,
		bottom = v_bottom,
		right = v_right
	}

	if KR_TARGET == "phone" then
		self.camera = {}
		self.camera.x = screen_w / 2
		self.camera.y = screen_h / 2
		self.camera.damped_x = nil
		self.camera.damped_y = nil
		self.camera.ww = visible_w * self.game_scale
		self.camera.wh = visible_h * self.game_scale
		self.camera.wl = v_left * self.game_scale
		self.camera.wr = v_right * self.game_scale
		self.camera.wt = (visible_h - v_top) * self.game_scale
		self.camera.wb = (visible_h - v_bottom) * self.game_scale
		self.camera.zoom = 1
		self.camera.min_zoom = aspect > 1.7777777777777777 and math.min(screen_w, MAX_SCREEN_ASPECT * screen_h) / (visible_w * self.game_scale) or 1
		self.camera.max_zoom = 2

		function self.camera:clamp()
			self.zoom = km.clamp(self.min_zoom, self.max_zoom, self.zoom)
			self.x = km.clamp(self.wl + self.ww * self.min_zoom / (2 * self.zoom), self.wr - self.ww * self.min_zoom / (2 * self.zoom), self.x)
			self.y = km.clamp(self.wt + self.wh / (2 * self.zoom), self.wb - self.wh / (2 * self.zoom), self.y)
		end

		function self.camera.tween(this, timer, time, x, y, zoom, ease)
			this.damped_x = nil
			this.damped_y = nil
			zoom = zoom or this.zoom
			x = x or this.x
			y = y or this.y

			this:cancel_tween(timer)

			this.tweener = timer:tween(time, this, {
				x = x,
				y = y,
				zoom = zoom
			}, ease, function()
				this.tweener = nil
			end)
		end

		function self.camera.cancel_tween(this, timer)
			if this.tweener then
				timer:cancel(this.tweener)

				this.tweener = nil
			end
		end
	end

	RU.init()

	self.store.ephemeral = {}

	self:_init_ui_card_cfg()
	simulation:init(self.store, self.simulation_systems)

	self.simulation = simulation

	game_gui:init(screen_w, screen_h, self)

	self.game_gui = game_gui

	if not self.store.level.show_comic_idx or self.store.level_mode ~= GAME_MODE_CAMPAIGN then
		S:queue(string.format("MusicBattlePrep_%02d", self.store.level_idx))
	end

	self:init_debug()
	signal.emit("game-start", self.store)
end

if DEBUG then
	function game:reload_gui()
		self.game_gui:destroy()

		local i18n = require("i18n")

		main:set_locale(i18n.current_locale)

		package.loaded.game_gui = nil
		self.game_gui = require("game_gui")

		self.game_gui:init(self.screen_w, self.screen_h, self)

		if self.store.main_hero then
			self.game_gui:add_hero(self.store.main_hero)
		end
	end
end

function game:restart()
	self.store.restarted = true
	self.store.ephemeral = {}

	self.simulation:init(self.store, self.simulation_systems)
	self.game_gui:init(self.screen_w, self.screen_h, self)
	S:stop_all()
	S:queue(string.format("MusicBattlePrep_%02d", self.store.level_idx))

	if PS then
		PS.paused = true
	end

	self:init_debug()
	signal.emit("game-start", self.store)
end

function game:destroy()
	self.game_gui:destroy()

	self.game_gui = nil

	RU.destroy()
end

function game:update_debug(dt)
	if self.DBG_AUTO_SEND then
		for k, ts in pairs(self.auto_send_list) do
			if game.store.tick_ts - ts > self.auto_send_interval then
				self.auto_send_list[k] = game.store.tick_ts

				local e = E:create_entity(k)

				e.nav_path.pi = self.dbg_active_pi
				e.nav_path.spi = self.dbg_use_random_subpath and math.random(1, 3) or 1
				e.nav_path.ni = P:get_start_node(self.dbg_active_pi)

				self.simulation:queue_insert_entity(e)
			end
		end
	end
end

function game:init_debug()
	if not DEBUG then
		return
	end

	DEBUG_KEYS_ON = true
	self.I = I
	self.DBG_DRAW_CLICKABLE = false
	self.DBG_DRAW_PATHS = nil
	self.DBG_DRAW_GRID = false
	self.DBG_DRAW_CENTERS = false
	self.DBG_ENEMY_PAGES = false
	self.DBG_DRAW_RALLY_RANGES = false
	self.DBG_DRAW_UNIT_RANGE = false
	self.DBG_DRAW_BULLET_TRAILS = false
	self.DBG_FPS_COUNTER = false
	self.PERF_TIME_GRAPH = false
	self.DBG_TIME_MULT = 1
	self.DBG_AUTO_SEND = false
	self.auto_send_list = {}
	self.auto_send_interval = 5
	self.dbg_use_random_subpath = true
	package.loaded["data.game_debug_data"] = nil

	local data = require("data.game_debug_data")

	self.current_enemy_page = data.default_page_for_level and data.default_page_for_level[self.store.level_idx] or data.default_page_for_terrain[self.store.level_terrain_type] or 1
	self.enemy_pages = data.enemy_pages
	self.enemy_keys = {
		"q",
		"w",
		"e",
		"r",
		"t",
		"y",
		"u",
		"i",
		"o",
		"p"
	}
	self.dbg_active_pi = 1

	if localuser_game_init then
		localuser_game_init()
	end

	if custom_script and custom_script.game_init then
		custom_script:game_init()
	end
end

function game:update(dt)
	if DEBUG then
		self:update_debug(dt)
	end

	if self.DBG_TIME_MULT then
		for i = 1, self.DBG_TIME_MULT do
			self.simulation:update(dt)
		end
	else
		self.simulation:update(dt)
	end

	self.game_gui:update(dt)
end

function game:keypressed(key, isrepeat)
	if self.store and self.store.ui_tune_on then
		if key == "f5" then
			self.store.ui_tune_on = false

			return true
		end

		self:_ui_tune_key(key)

		return true
	elseif key == "f5" then
		if self.store then
			self.store.ui_tune_on = true

			self:_init_ui_card_cfg()
		end

		return true
	end

	-- 蓝图第5步: 英雄复活3档抉择(优先级最高, 在抽牌/合成/技能之前互斥)
	if self.store and self.store.hero_revive_pending then
		local rp = self.store.hero_revive_pending
		local choice = nil
		if key == "1" then choice = "wait"
		elseif key == "2" then choice = "reduce"
		elseif key == "3" then choice = "instant" end
		if choice then
			if rp.chosen and rp.chosen ~= "wait" then return true end
			if choice == "wait" then
				rp.chosen = "wait"
			else
				local prices = self.store.hero_revive_prices or {reduce=80, instant=150}
				local price = prices[choice] or (choice == "reduce" and 80 or 150)
				if (self.store.player_gold or 0) < price then return true end
				self.store.player_gold = self.store.player_gold - price
				rp.chosen = choice
			end
			return true
		end
	end

	-- 蓝图第6步: 随机事件2选1(优先级:复活>事件>合成>抽牌; 在复活窗之后)
	if self.store and self.store.event_pending and self.store.pending_event then
		local choice = nil
		if key == "1" then choice = true
		elseif key == "2" then choice = false end
		if choice ~= nil then
			local ev = self.store.pending_event
			self:_resolve_event(ev and ev.id or 0, choice)
			return true
		end
	end

	-- 蓝图第1步: Esc取消塔卡选择(在F5调参分支之后, 不冲突)
	if key == "escape" and self.store and self.store.tower_pending then
		self.store.tower_pending = nil
		self.store.tower_sel = nil
		return true
	end

	-- 蓝图第2步: U/I/O 升级三个玩家主动技能(雷电/增援/英雄控制)
	local up_idx = nil
	if key == "u" then up_idx = 1
	elseif key == "i" then up_idx = 2
	elseif key == "o" then up_idx = 3 end
	if up_idx then
		self:_upgrade_user_power(up_idx)
		return true
	end

	-- 蓝图第4步: 合成模式键(G进/Esc退/分支1-2), 在抽牌判断之前互斥
	if self.store then
		if self.store.branch_pending then
			local choose = nil
			if key == "1" then choose = 1 elseif key == "2" then choose = 2 end
			if choose then
				self:do_branch_evolve(choose)
				return true  -- 分支消费1/2, 不传抽牌
			end
		end
		if key == "g" and not self.store.fuse_mode and not self.store.branch_pending then
			self.store.fuse_mode = true
			self.store.fuse_first = nil
			return true
		end
		if key == "escape" and (self.store.fuse_mode or self.store.branch_pending) then
			self.store.fuse_mode = false
			self.store.fuse_first = nil
			self.store.branch_pending = nil
			return true
		end
	end

	if self.store and self.store.hex_pick_pending and self.store.hex_options then
		local pick

		if key == "1" then
			pick = 1
		elseif key == "2" then
			pick = 2
		elseif key == "3" then
			pick = 3
		end

		if pick then
			local opt = self.store.hex_options[pick]

			if opt == 1 then
				self.store.player_gold = self.store.player_gold * 1.5
			elseif opt == 2 then
				self.store.lives = self.store.lives + 5
			elseif opt == 3 then
				if self.store.main_hero and self.store.main_hero.hero then
					self.store.main_hero.hero.xp = 115300
					self.store.main_hero.hero.level = 10
				end
			elseif opt == 4 then
				for _, e in pairs(self.store.entities) do
					if e.tower and e.attacks and e.attacks.list then
						for _, a in pairs(e.attacks.list) do
							if a.cooldown then
								a.cooldown = a.cooldown / 1.3
							end

							if a.cooldowns then
								for ci = 1, #a.cooldowns do
									a.cooldowns[ci] = a.cooldowns[ci] / 1.3
								end
							end
						end
					end
				end
			elseif opt == 5 then
				for _, e in pairs(self.store.entities) do
					if e.tower and e.attacks then
						if e.attacks.range then
							e.attacks.range = e.attacks.range * 1.5
						end

						if e.attacks.short_range then
							e.attacks.short_range = e.attacks.short_range * 1.5
						end
					end
				end
			elseif opt == 6 then
				self.store.hex_gold_mult = 2
			elseif opt == 7 then
				for _, e in pairs(self.store.entities) do
					if e.tower and e.attacks and e.attacks.list then
						for _, a in pairs(e.attacks.list) do
							local bn = a.bullet or a.bullets and a.bullets[1]

							if bn then
								local tpl = E:get_template(bn)

								if tpl and tpl.bullet then
									if tpl.bullet.damage_min then
										tpl.bullet.damage_min = tpl.bullet.damage_min * 1.5
									end

									if tpl.bullet.damage_max then
										tpl.bullet.damage_max = tpl.bullet.damage_max * 1.5
									end
								end
							end
						end
					end
				end
			end

			self.store.hex_pick_pending = nil
			self.store.hex_options = nil
			self.store.paused = false

			return true
		end
	end

	if DEBUG then
		if key == "/" then
			DEBUG_KEYS_ON = not DEBUG_KEYS_ON
		end

		if DEBUG_KEYS_ON and self:debug_keypressed(key, isrepeat) then
			return true
		end
	end

	return self.game_gui:keypressed(key, isrepeat)
end

-- 蓝图第2步: 升级玩家主动技能(只扣钱不产钱, 防刷金)
function game:_upgrade_user_power(idx)
	local st = self.store
	if not st or not st.user_power_levels then return end
	local lv = st.user_power_levels[idx]
	if not lv or lv >= (st.user_power_max_lv or 5) then return end
	local price = st.user_power_prices and st.user_power_prices[lv]
	if price then price = math.ceil(price * (st.event_shop_discount or 1)) end
	if not price or (st.player_gold or 0) < price then return end  -- 钱不够/无价格: 安全退出
	st.player_gold = st.player_gold - price
	st.user_power_levels[idx] = lv + 1
	-- 效果强度在施放时读 st.user_power_levels(唯一真相源); HUD/按钮CD由 draw/refresh_power_level 每帧读
end

-- 蓝图第6步: 随机事件结算
function game:_resolve_event(id, accept)
	local st = self.store
	if not st then return end
	-- 先关事件窗(清paused/pending, 避免事件⑤海克斯双重卡死)
	st.event_pending = nil
	st.pending_event = nil
	st.paused = false
	if not accept then return end  -- 拒绝: 零副作用
	local wgn = st.wave_group_number or 0
	if id == 1 then
		st.event_shop_discount = 0.5
		st.active_events[1] = {expiry = wgn + 3}
	elseif id == 2 then
		if (st.player_gold or 0) >= 100 then
			st.player_gold = st.player_gold - 100
			if math.random() < 0.5 then st.player_gold = st.player_gold + 200 end
		end
	elseif id == 3 then
		st.lives = math.max(1, (st.lives or 1) - 5)
		st.player_gold = (st.player_gold or 0) + 200
	elseif id == 4 then
		for _ = 1, 3 do
			if #(st.tower_hand or {}) < 6 then
				table.insert(st.tower_hand, ({"archer","mage","barrack","rock"})[math.random(1,4)])
			end
		end
	elseif id == 5 then
		self:_trigger_hex_now()
	elseif id == 6 then
		st.event_gold_mult = 2
		st.active_events[6] = {expiry = wgn + 2}
	elseif id == 7 then
		st.hero_revive_cd = 5
		st.active_events[7] = {expiry = wgn + 3}
	end
end

function game:_trigger_hex_now()
	local st = self.store
	if not st then return end
	local pool = {1,2,3,4,5,6,7}
	for k = #pool, 2, -1 do
		local r = math.random(k)
		pool[k], pool[r] = pool[r], pool[k]
	end
	st.hex_options = {pool[1], pool[2], pool[3]}
	st.hex_pick_pending = true
	st.paused = true
end

-- 蓝图第4步: 合成映射表(显式, 比gsub稳)
local FUSE_NEXT = {
    tower_archer_1 = "tower_archer_2", tower_archer_2 = "tower_archer_3",
    tower_mage_1 = "tower_mage_2", tower_mage_2 = "tower_mage_3",
    tower_barrack_1 = "tower_barrack_2", tower_barrack_2 = "tower_barrack_3",
    tower_rock_thrower_1 = "tower_rock_thrower_2", tower_rock_thrower_2 = "tower_rock_thrower_3"
}
local BRANCH_MAP = {
    tower_archer_3 = {"tower_silver", "tower_arcane"},
    tower_mage_3 = {"tower_wild_magus", "tower_high_elven"},
    tower_rock_thrower_3 = {"tower_druid", "tower_entwood"},
    tower_barrack_3 = {"tower_blade", "tower_forest"}
}

-- 蓝图第4步: 合成校验+升星(安全upgrade_to链, 不裸create_entity)
function game:_try_fuse(a, b)
    local st = self.store
    if not a or not b or a == b then return false end
    if not a.template_name or a.template_name ~= b.template_name then return false end
    if not a.tower or not b.tower or a.tower.level ~= b.tower.level then return false end
    if a.is_evolved or b.is_evolved then return false end
    local lv = a.tower.level
    if lv < 1 or lv > 3 then return false end
    if lv == 3 then
        local tpls = BRANCH_MAP[a.template_name]
        if not tpls then return false end
        st.branch_pending = {a = a, b = b, tpls = tpls}
        return true
    end
    local next_tpl = FUSE_NEXT[a.template_name]
    if not next_tpl then return false end
    a.tower.upgrade_to = next_tpl  -- systems安全链落地+复制a装备
    st.fuse_free = true
    self:_cleanup_fused_b(b)
    local spent = (a.tower.spent or 0) + (b.tower.spent or 0)
    st.player_gold = st.player_gold + math.floor(spent * (st.fuse_refund_factor or 0.1) + 0.5)
    return true
end

-- 蓝图第4步: 清理被消耗塔b(modifier/士兵/midas扣回/queue_remove)
function game:_cleanup_fused_b(b)
    local LU = require("level_utils")  -- 显式声明, 不依赖全局(Day1教训)
    local st, id = self.store, b and b.id
    if not b then return end
    for _, e in pairs(st.entities) do
        if e.modifier and e.modifier.target_id == id then
            LU.queue_remove(st, e)
        end
    end
    if b.barrack and b.barrack.soldiers then
        for _, so in pairs(b.barrack.soldiers) do
            if so.health then so.health.dead = true end
            LU.queue_remove(st, so)
        end
        b.barrack.soldiers = {}
    end
    if b.equipment then
        for _, eq in pairs(b.equipment) do
            if eq == "midas" then
                st.hand_of_midas_factor = math.max(0, (st.hand_of_midas_factor or 0) - 0.5)
            end
        end
    end
    LU.queue_remove(st, b)
end

-- 蓝图第4步: 3星分支进化(标记is_evolved+安全upgrade_to链)
function game:do_branch_evolve(choose)
    local st = self.store
    local bp = st.branch_pending
    if not bp then return end
    local a, b = bp.a, bp.b
    local tpl = bp.tpls and bp.tpls[choose]
    st.branch_pending = nil
    if not tpl or not a then return end
    a.is_evolved = true
    a.tower.upgrade_to = tpl
    st.fuse_free = true
    self:_cleanup_fused_b(b)
    local spent = (a.tower.spent or 0) + (b and b.tower and b.tower.spent or 0)
    st.player_gold = st.player_gold + math.floor(spent * (st.fuse_refund_factor or 0.1) + 0.5)
end

function game:_init_ui_card_cfg()
	local st = self.store

	if st.ui_card_cfg then
		return
	end

	st.ui_card_cfg = {
		rare_y = 6,
		rare_x = 246,
		desc_y = 188,
		glow_base = 128,
		icon_x = 90,
		glow_amp = 127,
		glow_div = 10,
		card_h = 276,
		glow_line = 3,
		gap = 320,
		font_key = "DroidSansMono",
		glow_line_epic = 4,
		font_seq = 16,
		icon_box = 100,
		font_hint = 13,
		card_w = 280,
		font_desc = 12,
		font_title = 18,
		glow_epic_base = 180,
		mask_alpha = 120,
		desc2_y = 220,
		rare_box = 24,
		soft_alpha = 60,
		cy = -138,
		icon_y = 62,
		desc1_y = 198,
		glow_epic_amp = 75,
		title_font = "Comic Book Italic",
		band_color = {
			48,
			41,
			35,
			255
		},
		gold_color = {
			255,
			215,
			0,
			255
		},
		names = {
			"GOLD x1.5",
			"LIFE +5",
			"HERO MAX LV",
			"TOWER SPD x1.3",
			"TOWER RANGE +50%",
			"GOLD DROP x2",
			"TOWER DMG x1.5"
		},
		colors = {
			{
				60,
				120,
				200
			},
			{
				60,
				180,
				80
			},
			{
				200,
				150,
				40
			},
			{
				180,
				70,
				120
			},
			{
				90,
				200,
				200
			},
			{
				220,
				180,
				50
			},
			{
				200,
				60,
				60
			}
		},
		desc1 = {
			"Instantly gain",
			"Gain 5 extra",
			"Hero to max",
			"All towers attack",
			"All towers gain",
			"Enemies drop",
			"All towers deal"
		},
		desc2 = {
			"50% more gold.",
			"lives this level.",
			"level & skills.",
			"30% faster.",
			"+50% attack range.",
			"double gold.",
			"50% more damage."
		},
		icons = {
			"nextwave_coin_0001",
			"heart_0001",
			"power_rank_0002",
			"power_button_icons_0002",
			"encyclopedia_tower_thumbs_0021",
			"nextwave_coin_0002",
			"power_button_icons_0001"
		},
		rarities = {
			"power_rank_0001",
			"power_rank_0001",
			"victory_star",
			"power_rank_0002",
			"power_rank_0002",
			"victory_star",
			"power_rank_0002"
		},
		rare = {
			1,
			1,
			3,
			2,
			2,
			3,
			2
		}
	}
	st.ui_tune_on = false
	st.ui_tune_sel = 1
end

function game:_ui_tune_key(key)
	local c = self.store.ui_card_cfg

	if not c then
		self:_init_ui_card_cfg()

		c = self.store.ui_card_cfg
	end

	local inc = love.keyboard.isDown("lshift") and 20 or 1
	local ctrl = love.keyboard.isDown("lctrl")

	if ctrl then
		if key == "up" then
			c.card_h = c.card_h - inc
		elseif key == "down" then
			c.card_h = c.card_h + inc
		elseif key == "right" then
			c.card_w = c.card_w + inc
		elseif key == "left" then
			c.card_w = c.card_w - inc
		end
	elseif key == "up" then
		c.cy = c.cy - inc
	elseif key == "down" then
		c.cy = c.cy + inc
	elseif key == "right" then
		c.gap = c.gap + inc
	elseif key == "left" then
		c.gap = c.gap - inc
	end

	if key == "-" then
		c.font_seq = math.max(1, c.font_seq - 1)
	elseif key == "=" then
		c.font_seq = math.min(200, c.font_seq + 1)
	end

	if key == "7" then
		c.glow_line = math.max(1, c.glow_line - 1)
	elseif key == "8" then
		c.glow_line = c.glow_line + 1
	end

	if key == "[" then
		self.store.ui_tune_sel = math.max(1, self.store.ui_tune_sel - 1)
	elseif key == "]" then
		self.store.ui_tune_sel = math.min(7, self.store.ui_tune_sel + 1)
	end

	if key == "space" or key == "return" then
		self:_export_ui_card_cfg()
	end
end

function game:_export_ui_card_cfg()
	local c = self.store.ui_card_cfg

	if not c then
		return
	end

	local function rgb(t)
		return string.format("{%d,%d,%d}", t[1], t[2], t[3])
	end

	local lines = {
		"ui_card_cfg = {",
		string.format("  gap=%s, card_w=%s, card_h=%s, cy=%s,", c.gap, c.card_w, c.card_h, c.cy),
		string.format("  glow_line=%s, glow_line_epic=%s, glow_base=%s, glow_amp=%s, glow_div=%s,", c.glow_line, c.glow_line_epic, c.glow_base, c.glow_amp, c.glow_div),
		string.format("  font_seq=%s, font_title=%s, font_desc=%s, font_hint=%s,", c.font_seq, c.font_title, c.font_desc, c.font_hint),
		string.format("  band_color=%s, gold_color=%s, soft_alpha=%s, mask_alpha=%s,", rgb(c.band_color), rgb(c.gold_color), c.soft_alpha, c.mask_alpha),
		string.format("  icon_x=%s, icon_y=%s, icon_box=%s, rare_x=%s, rare_y=%s, rare_box=%s,", c.icon_x, c.icon_y, c.icon_box, c.rare_x, c.rare_y, c.rare_box),
		string.format("  desc_y=%s, desc1_y=%s, desc2_y=%s,", c.desc_y, c.desc1_y, c.desc2_y),
		"}"
	}
	local out = table.concat(lines, "\n")

	log.debug("\n=== UI CARD CFG EXPORT ===\n%s\n=========================\n", out)

	self.store.ui_card_export = out
end

function game:keyreleased(key, isrepeat)
	self.game_gui:keyreleased(key, isrepeat)
end

-- 蓝图第1步: 底部塔卡栏命中矩形(与ui_dev的draw共用同一公式)
-- 蓝图第3步: 装备效果应用(全局函数, systems升级迁移/game_gui装上共用)
-- sign=1装/-1卸; e._equip_applied[id]幂等守卫(升级迁移前外部重置该表即可重应用)
function game_apply_equipment(store, e, id, sign)
    sign = sign or 1
    if not e or not store then return end
    e._equip_applied = e._equip_applied or {}
    if sign > 0 and e._equip_applied[id] then return end
    if id == "crit" then
        if e.attacks and e.attacks.list then
            for _, a in pairs(e.attacks.list) do
                if a.critical_chances then
                    for lv = 1, #a.critical_chances do
                        a.critical_chances[lv] = (sign > 0) and 0.5 or 0.05
                    end
                elseif sign > 0 then
                    a.critical_chances = {0.5, 0.5, 0.5}
                end
            end
        end
    elseif id == "range" then
        if e.attacks and e.attacks.range then
            e.attacks.range = e.attacks.range * (sign > 0 and 1.3 or (1 / 1.3))
        end
    elseif id == "speed" then
        if e.attacks and e.attacks.list then
            for _, a in pairs(e.attacks.list) do
                if a.cooldown then a.cooldown = a.cooldown * (sign > 0 and 0.75 or (1 / 0.75)) end
                if a.cooldowns then
                    for ci = 1, #a.cooldowns do
                        a.cooldowns[ci] = a.cooldowns[ci] * (sign > 0 and 0.75 or (1 / 0.75))
                    end
                end
            end
        end
    elseif id == "midas" then
        store.hand_of_midas_factor = (store.hand_of_midas_factor or 0) + sign * 0.5
    end
    if sign > 0 then e._equip_applied[id] = true else e._equip_applied[id] = nil end
end

-- 蓝图第3步: 商店命中矩形(与ui_dev draw共用同一公式, 右上4装备竖排)
function game:_equip_item_rect(i)
    -- HUD重塑: 2x2 网格(原4x1竖排太占高)
    local col = (i - 1) % 2
    local row = math.floor((i - 1) / 2)
    local cw, ch, gap = 104, 40, 4
    local x0 = self.screen_w - (cw * 2 + gap + 20)   -- 右侧留20px边距
    local y0 = 8
    return x0 + col * (cw + gap), y0 + row * (ch + gap), cw, ch
end

function game:_equip_shop_hit(x, y)
    local st = self.store
    if not st or not st.equip_prices then return false end
    local ids = {"crit", "range", "speed", "midas"}
    for i = 1, 4 do
        local rx, ry, rw, rh = self:_equip_item_rect(i)
        if x >= rx and x <= rx + rw and y >= ry and y <= ry + rh then
            self:_buy_equip(ids[i])
            return true
        end
    end
    return false
end

function game:_buy_equip(id)
    local st = self.store
    local price = st.equip_prices and st.equip_prices[id]
    if price then price = math.ceil(price * (st.event_shop_discount or 1)) end
    if not price or (st.player_gold or 0) < price then return end
    st.player_gold = st.player_gold - price
    st.equip_pending = id
end

function game:_tower_card_rect(i)
	local cw, ch, gap = 60, 50, 4
	local total_w = 6 * cw + 5 * gap
	local x0 = (self.screen_w - total_w) / 2
	local y0 = self.screen_h - ch - 110
	return x0 + (i - 1) * (cw + gap), y0, cw, ch
end

function game:_tower_card_hit(x, y)
	local st = self.store
	if not st or not st.tower_hand then return false end
	for i = 1, 6 do
		local rx, ry, rw, rh = self:_tower_card_rect(i)
		if x >= rx and x <= rx + rw and y >= ry and y <= ry + rh then
			if i <= #st.tower_hand then
				if st.tower_sel == i then  -- 再点同一卡: 取消选择
					st.tower_sel = nil
					st.tower_pending = nil
				else
					st.tower_sel = i
					st.tower_pending = st.tower_hand[i]  -- 卡牌存的是塔种key
				end
			end
			return true
		end
	end
	return false
end

function game:mousepressed(x, y, button, istouch)
	-- 蓝图第1步: 塔卡栏点击优先(命中则拦截, 不传game_gui)
	if self:_tower_card_hit(x, y) then return true end
	-- 蓝图第3步: 商店点击(右上4装备, 命中则拦截)
	if self:_equip_shop_hit(x, y) then return true end
	self.game_gui:mousepressed(x, y, button, istouch)
end

function game:mousereleased(x, y, button, istouch)
	self.game_gui:mousereleased(x, y, button, istouch)
end

function game:wheelmoved(dx, dy)
	if self.game_gui.wheelmoved then
		self.game_gui:wheelmoved(dx, dy)
	end
end

function game:touchpressed(id, x, y, dx, dy, pressure)
	if game_gui.touchpressed then
		self.game_gui:touchpressed(id, x, y, dx, dy, pressure)
	end
end

function game:touchreleased(id, x, y, dx, dy, pressure)
	if self.game_gui.touchreleased then
		self.game_gui:touchreleased(id, x, y, dx, dy, pressure)
	end
end

function game:touchmoved(id, x, y, dx, dy, pressure)
	if self.game_gui.touchmoved then
		self.game_gui:touchmoved(id, x, y, dx, dy, pressure)
	end
end

function game:gamepadaxis(joystick, axis, value)
	if self.game_gui.gamepadaxis then
		self.game_gui:gamepadaxis(joystick, axis, value)
	end
end

function game:gamepadpressed(joystick, button)
	if self.game_gui.gamepadpressed then
		self.game_gui:gamepadpressed(joystick, button)
	end
end

function game:gamepadreleased(joystick, button)
	if self.game_gui.gamepadreleased then
		self.game_gui:gamepadreleased(joystick, button)
	end
end

function game:joystickpressed(joystick, button)
	if self.game_gui.joystickpressed then
		self.game_gui:joystickpressed(joystick, button)
	end
end

function game:joystickreleased(joystick, button)
	if self.game_gui.joystickreleased then
		self.game_gui:joystickreleased(joystick, button)
	end
end

function game:joystickadded(joystick)
	if self.game_gui.joystickadded then
		self.game_gui:joystickadded(joystick)
	end
end

function game:joystickremoved(joystick)
	if self.game_gui.joystickremoved then
		self.game_gui:joystickremoved(joystick)
	end
end

function game:focus(focus)
	if self.game_gui.focus then
		self.game_gui:focus(focus)
	end
end

function game:get_ism_state()
	if self.game_gui and self.game_gui.get_ism_state then
		return self.game_gui:get_ism_state()
	end
end

-- 蓝图塔卡栏: 塔种→塔大图 sprite key (recon 权威: tower_data[1..4]=archer/barrack/mage/rock)
local TOWER_ICON = {
	archer = "encyclopedia_towers_0001",
	barrack = "encyclopedia_towers_0002",
	mage = "encyclopedia_towers_0003",
	rock = "encyclopedia_towers_0004"
}

function game:draw()
	self:draw_game()

	if self.store then
		-- 奥术余烬: 左侧常驻属性栏(替代原版英雄头像+技能按钮)
		local px, py, pw, ph = 8, 80, 240, 150
		G.setColor(32, 20, 16, 220)
		G.rectangle("fill", px, py, pw, ph)
		G.setColor(140, 110, 60, 255)
		G.setLineWidth(2)
		G.rectangle("line", px, py, pw, ph)
		G.setLineWidth(1)
		G.setFont(F:f("DroidSansMono", 13))
		G.setColor(255, 215, 0, 255)
		G.print("ARCANE EMBER", px + 12, py + 10)
		G.setColor(255, 255, 255, 255)
		G.print("LIFE   " .. tostring(self.store.lives or 0), px + 12, py + 34)
		G.print("GOLD   " .. tostring(self.store.player_gold or 0), px + 12, py + 54)
		G.print("WAVE   " .. tostring(self.store.wave_group_number or 0) .. "/" .. tostring(self.store.wave_group_total or 0), px + 12, py + 74)
		local lv = self.store.user_power_levels or {1,1,1}
		G.setColor(120, 220, 120, 255)
		G.print("SKILLS P1:" .. tostring(lv[1] or 1) .. " P2:" .. tostring(lv[2] or 1) .. " P3:" .. tostring(lv[3] or 1), px + 12, py + 98)
		G.setColor(180, 180, 180, 255)
		G.print("[1/2/3] cast  [U/I/O] up", px + 12, py + 120)
		G.setColor(255, 255, 255, 255)
		G.setFont(F:f("DroidSansMono", 13))
	end

	if self.store and self.store.hex_pick_pending and self.store.hex_options then
		local cfg = self.store.ui_card_cfg

		if not cfg and self._init_ui_card_cfg then
			self:_init_ui_card_cfg()

			cfg = self.store.ui_card_cfg
		end

		cfg = cfg or {}

		G.setColor(0, 0, 0, cfg.mask_alpha or 120)
		G.rectangle("fill", 0, 0, self.screen_w, self.screen_h)

		local s = self.game_scale or 1
		local ccx = self.game_ref_origin.x + self.ref_w * s / 2
		local ccy = self.game_ref_origin.y + self.ref_h * s / 2

		G.push()
		G.translate(ccx, ccy)
		G.scale(s, s)

		local names = cfg.names or {
			"GOLD x1.5",
			"LIFE +5",
			"HERO MAX LV",
			"TOWER SPD x1.3",
			"TOWER RANGE +50%",
			"GOLD DROP x2",
			"TOWER DMG x1.5"
		}
		local colors = cfg.colors or {
			{
				60,
				120,
				200
			},
			{
				60,
				180,
				80
			},
			{
				200,
				150,
				40
			},
			{
				180,
				70,
				120
			},
			{
				90,
				200,
				200
			},
			{
				220,
				180,
				50
			},
			{
				200,
				60,
				60
			}
		}
		local desc1 = cfg.desc1 or {
			"Instantly gain",
			"Gain 5 extra",
			"Hero to max",
			"All towers attack",
			"All towers gain",
			"Enemies drop",
			"All towers deal"
		}
		local desc2 = cfg.desc2 or {
			"50% more gold.",
			"lives this level.",
			"level & skills.",
			"30% faster.",
			"+50% attack range.",
			"double gold.",
			"50% more damage."
		}
		local icons = cfg.icons or {
			"nextwave_coin_0001",
			"heart_0001",
			"power_rank_0002",
			"power_button_icons_0002",
			"encyclopedia_tower_thumbs_0021",
			"nextwave_coin_0002",
			"power_button_icons_0001"
		}
		local rarities = cfg.rarities or {
			"power_rank_0001",
			"power_rank_0001",
			"victory_star",
			"power_rank_0002",
			"power_rank_0002",
			"victory_star",
			"power_rank_0002"
		}
		local rare = cfg.rare or {
			1,
			1,
			3,
			2,
			2,
			3,
			2
		}
		local band = cfg.band_color or {
			48,
			41,
			35,
			255
		}
		local gold = cfg.gold_color or {
			255,
			215,
			0,
			255
		}
		local font_key = cfg.font_key or "DroidSansMono"
		local title_font = cfg.title_font or "Comic Book Italic"
		local font_seq = cfg.font_seq or 16
		local font_title = cfg.font_title or 18
		local font_desc = cfg.font_desc or 12
		local font_hint = cfg.font_hint or 13
		local soft_alpha = cfg.soft_alpha or 60
		local glow_line = cfg.glow_line or 3
		local glow_line_epic = cfg.glow_line_epic or 4
		local glow_base = cfg.glow_base or 128
		local glow_amp = cfg.glow_amp or 127
		local glow_div = cfg.glow_div or 10
		local glow_epic_base = cfg.glow_epic_base or 180
		local glow_epic_amp = cfg.glow_epic_amp or 75
		local icon_x = cfg.icon_x or 90
		local icon_y = cfg.icon_y or 62
		local icon_box = cfg.icon_box or 100
		local rare_x = cfg.rare_x or 246
		local rare_y = cfg.rare_y or 6
		local rare_box = cfg.rare_box or 24
		local desc_y = cfg.desc_y or 188
		local desc1_y = cfg.desc1_y or 198
		local desc2_y = cfg.desc2_y or 220
		local gap = cfg.gap or 320
		local card_w = cfg.card_w or 280
		local card_h = cfg.card_h or 276
		local cy_base = cfg.cy or -138

		local function draw_hex_icon(key, ix, iy, box)
			local isp = I:s(key, true)

			if not isp or not isp.size then
				return
			end

			local sc = box / math.max(isp.size[1], isp.size[2])
			local w = isp.size[1] * sc
			local h = isp.size[2] * sc

			G.setColor(255, 255, 255, 255)
			G.draw(I:i(isp.atlas), isp.quad, ix + (box - w) / 2, iy + (box - h) / 2, 0, sc, sc)
		end

		for k = 1, 3 do
			local opt = self.store.hex_options[k]
			local cx = (k - 2) * gap - 140
			local cy = cy_base
			local c = colors[opt]

			G.setColor(c[1], c[2], c[3], soft_alpha)
			G.rectangle("fill", cx - 10, cy - 10, card_w + 20, card_h + 20)
			G.setColor(c[1], c[2], c[3], 255)
			G.rectangle("fill", cx, cy, card_w, card_h)

			local ss = I:s("heroPortrait_selected", true) or I:s("heroPortrait_0001", true)

			if ss and ss.size then
				local scale = card_w / ss.size[1]

				G.setColor(255, 255, 255, 255)
				G.draw(I:i(ss.atlas), ss.quad, cx, cy, 0, scale, scale)
			end

			local pulse = glow_base + glow_amp * math.sin((self.store.tick_ts or 0) / glow_div)
			local is_epic = rare[opt] == 3

			if is_epic then
				pulse = glow_epic_base + glow_epic_amp * math.sin((self.store.tick_ts or 0) / glow_div)
			end

			G.setBlendMode("add")
			G.setColor(c[1], c[2], c[3], pulse)
			G.setLineWidth(is_epic and glow_line_epic or glow_line)
			G.rectangle("line", cx - 4, cy - 4, card_w + 8, card_h + 8)

			if is_epic then
				draw_hex_icon("glow_ico_main", cx - 20, cy - 20, 40)
			end

			G.setLineWidth(1)
			G.setBlendMode("alpha")
			G.setColor(band[1], band[2], band[3], band[4] or 255)
			G.rectangle("fill", cx, cy, card_w, 36)
			G.setFont(F:f(font_key, font_seq))
			G.setColor(gold[1], gold[2], gold[3], gold[4] or 255)
			G.print("[" .. k .. "]", cx + 8, cy + 9)
			G.setFont(F:f(title_font, font_title))
			G.setColor(gold[1], gold[2], gold[3], gold[4] or 255)
			G.print(names[opt], cx + 46, cy + 8)
			draw_hex_icon(icons[opt], cx + icon_x, cy + icon_y, icon_box)
			draw_hex_icon(rarities[opt], cx + rare_x, cy + rare_y, rare_box)
			G.setColor(band[1], band[2], band[3], band[4] or 255)
			G.rectangle("fill", cx, cy + desc_y, card_w, 88)
			G.setFont(F:f(font_key, font_desc))
			G.setColor(255, 255, 255, 255)
			G.print(desc1[opt], cx + 14, cy + desc1_y)
			G.print(desc2[opt], cx + 14, cy + desc2_y)
		end

		G.setFont(F:f(font_key, font_hint))
		G.setColor(gold[1], gold[2], gold[3], gold[4] or 255)
		G.print("== HEX CHOICE: press 1 / 2 / 3 ==", -132, -175)
		G.setColor(255, 255, 255, 255)
		G.pop()
		G.setFont(F:f(font_key, font_hint))
		G.setColor(255, 255, 255, 255)
	end

	if self.store and self.store.ui_tune_on then
		local c = self.store.ui_card_cfg or {}

		G.setColor(255, 255, 0, 255)
		G.setFont(F:f("DroidSansMono", 13))
		G.print(string.format("UI TUNE ON | sel:%s gap:%s card:%sx%s cy:%s line:%s/%s font:%s/%s/%s", self.store.ui_tune_sel or 1, c.gap, c.card_w, c.card_h, c.cy, c.glow_line, c.glow_line_epic, c.font_seq, c.font_title, c.font_desc), 10, 10)
		G.print("arrows:pos/shift:20/ctrl:size -/=:font 7/8:line []:sel space:EXPORT F5:toggle", 10, 28)

		if self.store.ui_card_export then
			G.print("EXPORT:", 10, 46)
			G.print(self.store.ui_card_export, 10, 62)
		end

		G.setColor(255, 255, 255, 255)
		G.setFont(F:f("DroidSansMono", 13))
	end

	-- 蓝图§10第1步: 底部塔卡栏(屏幕坐标, pop之后; 仅本关有 tower_hand 时画)
	if self.store and self.store.tower_hand then
		local hand = self.store.tower_hand
		local n = #hand
		-- 画/点共用坐标公式: rules_dev 的 _tower_card_rect 返回 x,y,w,h; 方法缺失守卫跳过不崩
		if self._tower_card_rect then
			for ci = 1, 6 do
				local tx, ty, tw, th = self:_tower_card_rect(ci)
				-- 卡槽底
				G.setColor(30, 30, 30, 200)
				G.rectangle("fill", tx, ty, tw, th)
				if ci <= n then
					local kind = hand[ci]
					local key = kind and TOWER_ICON[kind]
					local isp = key and I:s(key, true)
					if isp and isp.size then
						local isc = math.min(tw / isp.size[1], th / isp.size[2])
						G.setColor(255, 255, 255, 255)
						G.draw(I:i(isp.atlas), isp.quad, tx, ty, 0, isc, isc)
					else
						-- 图标缺失: 纯色块+序号文字兜底, 不崩
						G.setColor(80, 80, 80, 255)
						G.rectangle("fill", tx + 2, ty + 2, tw - 4, th - 4)
						G.setColor(255, 255, 255, 255)
						G.setFont(F:f("DroidSansMono", 12))
						G.print(tostring(ci), tx + 6, ty + 6)
					end
					-- 选中高亮
					if self.store.tower_sel == ci then
						G.setColor(255, 215, 0, 255)
						G.setLineWidth(2)
						G.rectangle("line", tx, ty, tw, th)
						G.setLineWidth(1)
					end
				end
				G.setColor(255, 255, 255, 255)
			end
		end
	end

	-- 蓝图§10第2步: 三主动技能等级 HUD(屏幕坐标, 塔卡栏上方; 仅本关有等级表时画)
	if self.store and self.store.user_power_levels then
		local lv = self.store.user_power_levels or {1, 1, 1}
		-- HUD重塑: 技能等级暂不显示(等属性面板统一展示), 升级功能保留(U/I/O仍可用)
	end

	-- 蓝图§10第3步: 右上装备商店(屏幕坐标, 仅本关有 equip_prices 时画)
	if self.store and self.store.equip_prices then
		-- 装备→图标 key(全部 recon 确证存在, I:s nil守卫) 与 显示名/价格顺序
		local EQUIP_ICON = {
			crit = "power_button_icons_0001",
			range = "encyclopedia_tower_thumbs_0021",
			speed = "power_button_icons_0002",
			midas = "nextwave_coin_0001"
		}
		local equip_order = {"crit", "range", "speed", "midas"}
		local equip_label = {crit = "CRIT", range = "RANGE", speed = "SPEED", midas = "MIDAS"}
		local prices = self.store.equip_prices
		-- 画/点共用坐标: rules_dev 定义 _equip_item_rect(i) 返回 x,y,w,h; 方法缺失守卫跳过不崩
		if self._equip_item_rect then
		for ei = 1, 4 do
			local id = equip_order[ei]
			local ex, ey, iw, ih = self:_equip_item_rect(ei)
			local price = prices[id]
			-- 卡槽底: 原生深棕木质感 + 金色细边
			G.setColor(48, 38, 28, 225)
			G.rectangle("fill", ex, ey, iw, ih)
			G.setColor(140, 110, 60, 255)
			G.setLineWidth(1)
			G.rectangle("line", ex + 0.5, ey + 0.5, iw - 1, ih - 1)
			-- 图标(nil守卫, 找不到纯色块+文字兜底)
			local key = EQUIP_ICON[id]
			local isp = key and I:s(key, true)
			if isp and isp.size then
				local isc = math.min(26 / isp.size[1], 26 / isp.size[2])
				G.setColor(255, 255, 255, 255)
				G.draw(I:i(isp.atlas), isp.quad, ex + 2, ey + 2, 0, isc, isc)
			else
				G.setColor(90, 60, 120, 255)
				G.rectangle("fill", ex + 2, ey + 2, ih - 4, ih - 4)
				G.setColor(255, 255, 255, 255)
				G.setFont(F:f("DroidSansMono", 12))
				G.print(string.sub(id, 1, 1):upper(), ex + 8, ey + 10)
			end
			-- 名称+价格: 钱不够显灰, 够显金
			local gold = self.store.player_gold or 0
			if price and gold >= price then
				G.setColor(255, 215, 0, 255)
			else
				G.setColor(150, 150, 150, 255)
			end
			G.setFont(F:f("DroidSansMono", 12))
			G.print(equip_label[id] .. " " .. tostring(price or "?"), ex + 30, ey + 14)
			-- 待装高亮
			if self.store.equip_pending == id then
				G.setColor(255, 215, 0, 255)
				G.setLineWidth(2)
				G.rectangle("line", ex, ey, iw, ih)
				G.setLineWidth(1)
			end
			G.setColor(255, 255, 255, 255)
		end
		end
		G.setFont(F:f("DroidSansMono", 13))
	end

	-- 蓝图§10第4步: 合成分支2选1弹窗(屏幕坐标, 仅 branch_pending 时画)
	if self.store and self.store.branch_pending then
		local bp = self.store.branch_pending
		-- 塔名: 优先 rules_dev 填的 bp.names, 缺失用显式表从 tpls 映射兜底
		local BRANCH_NAMES = {
			tower_silver = "Silver Archer", tower_arcane = "Arcane Archer",
			tower_wild_magus = "Wild Magus", tower_high_elven = "High Elven",
			tower_druid = "Great Druid", tower_entwood = "Entwood",
			tower_blade = "Blade Dancer", tower_forest = "Forest Guardian"
		}
		-- 遮罩(屏幕坐标)
		G.setColor(0, 0, 0, 140)
		G.rectangle("fill", 0, 0, self.screen_w, self.screen_h)
		-- 中心框
		local pcx = self.screen_w / 2 - 140
		local pcy = self.screen_h / 2 - 100
		G.setColor(30, 30, 30, 230)
		G.rectangle("fill", pcx, pcy, 280, 160)
		G.setColor(255, 215, 0, 255)
		G.setLineWidth(2)
		G.rectangle("line", pcx, pcy, 280, 160)
		G.setLineWidth(1)
		local names = bp.names or {}
		local tpls = bp.tpls or {}
		for oi = 1, 2 do
			local tpl = tpls[oi]
			local nm = names[oi] or (tpl and BRANCH_NAMES[tpl]) or tostring(tpl or "?")
			local iy = pcy + 42 + (oi - 1) * 46
			-- 图标(tpl 对应塔大图/缩略图, I:s nil守卫, 找不到跳过不崩)
			if tpl then
				local ik = "encyclopedia_tower_thumbs_" .. string.format("%04d", 21 + oi)
				local isp = I:s(ik, true)
				if isp and isp.size then
					local isc = math.min(28 / isp.size[1], 28 / isp.size[2])
					G.setColor(255, 255, 255, 255)
					G.draw(I:i(isp.atlas), isp.quad, pcx + 14, iy - 6, 0, isc, isc)
				end
			end
			G.setColor(255, 215, 0, 255)
			G.setFont(F:f("DroidSansMono", 14))
			G.print("[" .. oi .. "] " .. nm, pcx + 52, iy)
		end
		G.setColor(255, 215, 0, 255)
		G.setFont(F:f("Comic Book Italic", 18))
		G.print("EVOLVE!  press 1 / 2", pcx + 40, pcy + 8)
		G.setColor(255, 255, 255, 255)
		G.setFont(F:f("DroidSansMono", 13))
	end

	-- 蓝图§10第5步: 英雄复活3档抉择窗(屏幕坐标, 仅 hero_revive_pending 时画; 优先级最高)
	if self.store and self.store.hero_revive_pending then
		local rp = self.store.hero_revive_pending
		local hx = self.screen_w / 2
		local hy = self.screen_h / 2
		-- 遮罩
		G.setColor(0, 0, 0, 140)
		G.rectangle("fill", 0, 0, self.screen_w, self.screen_h)
		-- 复活图标(heart_0001, I:s nil守卫)
		local risp = I:s("heart_0001", true)
		if risp and risp.size then
			local rsc = math.min(36 / risp.size[1], 36 / risp.size[2])
			G.setColor(255, 255, 255, 255)
			G.draw(I:i(risp.atlas), risp.quad, hx - 18, hy - 118, 0, rsc, rsc)
		end
		-- 标题
		G.setColor(255, 215, 0, 255)
		G.setFont(F:f("Comic Book Italic", 18))
		G.print("HERO DOWN! Revive?", hx - 90, hy - 76)
		-- 倒计时(秒)
		local remain = math.max(0, math.floor(((rp.cd_ticks or 0) - (self.store.tick_ts - (rp.death_ts or 0))) / FPS))
		local prices = self.store.hero_revive_prices or {}
		local reduce_price = prices.reduce or 80
		local instant_price = prices.instant or 150
		local gold = self.store.player_gold or 0
		G.setFont(F:f("DroidSansMono", 14))
		-- 档1: 免费等待
		if rp.chosen == "wait" then G.setColor(255, 215, 0, 255) else G.setColor(255, 255, 255, 255) end
		G.print(string.format("[1] Wait 10s (Free)  [%ds]", remain), hx - 130, hy - 38)
		-- 档2: 半价减半等待, 钱不够显灰
		if gold >= reduce_price then G.setColor(255, 215, 0, 255) else G.setColor(150, 150, 150, 255) end
		if rp.chosen == "reduce" or rp.chosen == "reduced_applied" then G.setColor(160, 255, 160, 255) end
		G.print(string.format("[2] Half wait (%d gold)", reduce_price), hx - 130, hy - 8)
		-- 档3: 立即复活, 钱不够显灰
		if gold >= instant_price then G.setColor(255, 215, 0, 255) else G.setColor(150, 150, 150, 255) end
		if rp.chosen == "instant" then G.setColor(160, 255, 160, 255) end
		G.print(string.format("[3] Instant (%d gold)", instant_price), hx - 130, hy + 22)
		G.setColor(255, 255, 255, 255)
		G.setFont(F:f("DroidSansMono", 13))
	-- 蓝图第6步: 随机事件2选1弹窗(优先级在复活窗之后绘制)
	if self.store and self.store.event_pending and self.store.pending_event then
		local ev = self.store.pending_event
		G.setColor(0, 0, 0, 140)
		G.rectangle("fill", 0, 0, self.screen_w, self.screen_h)
		G.setColor(255, 215, 0)
		G.setFont(F:f("Comic Book Italic", 24))
		G.print("RANDOM EVENT", self.screen_w/2 - 110, self.screen_h/2 - 90)
		G.setFont(F:f("DroidSansMono", 16))
		G.print(ev.name or "EVENT", self.screen_w/2 - 110, self.screen_h/2 - 50)
		G.setFont(F:f("DroidSansMono", 13))
		G.print(ev.desc or "", self.screen_w/2 - 160, self.screen_h/2 - 20)
		G.print("[1] ACCEPT    [2] DECLINE", self.screen_w/2 - 110, self.screen_h/2 + 20)
		G.setFont(F:f("DroidSansMono", 13))
		G.setColor(255, 255, 255, 255)
	end
	end
end

function game:draw_enemy_pages()
	local function print_sh(str, x, y, color)
		color = color and color or {
			255,
			255,
			255
		}

		G.setColor(0, 0, 0)
		G.print(str, x + 1, y + 1)
		G.setColor(unpack(color))
		G.print(str, x, y)
		G.setColor(255, 255, 255)
	end

	local sw, sh, scale, origin = SU.clamp_window_aspect(self.screen_w, self.screen_h, self.screen_w, self.screen_h)

	G.setColor(0, 0, 0, 100)
	G.rectangle("fill", origin.x + 5, self.screen_h / 2 - 5, 270, self.screen_h / 3)

	local names = self.enemy_pages[self.current_enemy_page]
	local x, y = math.floor(origin.x + 10), self.screen_h / 2

	G.setFont(F:f("DroidSansMono", 13))

	for i, n in ipairs(names) do
		local key = self.enemy_keys[i]

		print_sh(string.format("%s: %s", key, n), x, y, self.auto_send_list[n] and {
			255,
			100,
			100
		} or {
			255,
			255,
			255
		})

		y = y + 12
	end

	G.setColor(255, 255, 255)

	y = y + 12

	print_sh("[: prev page", x, y)

	y = y + 12

	print_sh("]: next page", x, y)

	y = y + 12

	if self.DBG_AUTO_SEND then
		print_sh("=: auto send (ON)", x, y)
	else
		print_sh("=: auto send (OFF)", x, y)
	end

	y = y + 12

	print_sh(string.format(";: use random subpath: %s", self.dbg_use_random_subpath), x, y)

	y = y + 12

	print_sh(string.format(":: remove existing mods: %s", self.DBG_REMOVE_EXISTING_MODS), x, y)

	y = y + 12

	print_sh(string.format("+/-: auto send time (%s sec)", self.auto_send_interval), x, y)

	if self.store.game_outcome then
		y = y + 12

		print_sh("Lives checking OFF (store.game_outcome set)", x, y)
	end

	y = y + 12

	print_sh(string.format("z/Z: time warp (%sx)", self.DBG_TIME_MULT), x, y)

	y = y + 12

	print_sh(string.format("f9/f10: enemy speed factor (%sx)", GS.difficulty_enemy_speed_factor[self.store.level_difficulty]), x, y)

	y = y + 12

	print_sh(string.format("DEBUG KEYS ARE %s", DEBUG_KEYS_ON and "ON" or "OFF"), x, y)

	y = y + 12

	print_sh(string.format("Frame: %if", self.store.tick_ts * FPS), x, y)

	if self.store._lap_start then
		y = y + 12

		local sta = self.store._lap_start
		local sto = self.store._lap_stop or 0

		print_sh(string.format(",/.: Chrono: %i->%i=%if (%.2fs)", sta * FPS, sto * FPS, (sto - sta) * FPS, sto - sta), x, y)
	end
end

if DEBUG then
	function game:debug_keypressed(key, isrepeat)
		local shift = love.keyboard.isDown("rshift") or love.keyboard.isDown("lshift")
		local ctrl = love.keyboard.isDown("lctrl") or love.keyboard.isDown("lctrl")

		if key == "1" then
			self.store.player_gold = self.store.player_gold + 999999
		elseif key == "2" then
			LU.kill_all_enemies(self.store, true)
		elseif key == "3" then
			self.store.force_next_wave = true
		elseif key == "4" then
			self.store.lives = 999999
		elseif key == "5" then
			local e5 = self.game_gui and self.game_gui.selected_entity

			if e5 then
				local function fastify(a)
					if type(a) ~= "table" then
						return
					end

					if a.cooldown then
						a.cooldown = 0.05
					end

					if a.cooldowns then
						for ci = 1, #a.cooldowns do
							a.cooldowns[ci] = 0.05
						end
					end

					if a.list then
						for _, sub in pairs(a.list) do
							fastify(sub)
						end
					end
				end

				fastify(e5.attacks)
				fastify(e5.melee)
				fastify(e5.timed_attacks)
			end
		end

		local function remove_all_modifiers()
			log.error("remove_all_modifiers")

			for _, e in pairs(self.store.entities) do
				if e.modifier then
					self.simulation:queue_remove_entity(e)
				end
			end
		end

		local function apply_modifier(name, e)
			if e then
				local m = E:create_entity(name)

				m.modifier.target_id = e.id
				m.pos = V.vclone(e.pos)

				self.simulation:queue_insert_entity(m)
			else
				for _, e in pairs(self.store.entities) do
					if e.enemy then
						local m = E:create_entity(name)

						m.modifier.target_id = e.id
						m.pos = V.vclone(e.pos)

						self.simulation:queue_insert_entity(m)
					end
				end
			end
		end

		if self.DBG_ENEMY_PAGES and table.contains(self.enemy_keys, key) and #self.enemy_pages[self.current_enemy_page] >= table.keyforobject(self.enemy_keys, key) then
			local idx = table.keyforobject(self.enemy_keys, key)
			local template_name = self.enemy_pages[self.current_enemy_page][idx]
			local e = E:create_entity(template_name)

			if e and e.enemy then
				e.enemy.wave_group_idx = km.clamp(1, 99999, game.store.wave_group_number)
				e.nav_path.pi = self.dbg_active_pi
				e.nav_path.spi = self.dbg_use_random_subpath and math.random(1, 3) or 1
				e.nav_path.ni = P:get_start_node(self.dbg_active_pi)

				if self.DBG_AUTO_SEND then
					if self.auto_send_list[e.template_name] then
						self.auto_send_list[e.template_name] = nil
					else
						self.auto_send_list[e.template_name] = 0
					end
				end

				if not self.DBG_AUTO_SEND then
					self.simulation:queue_insert_entity(e)
				end
			elseif e and e.modifier and not isrepeat then
				if self.DBG_REMOVE_EXISTING_MODS then
					remove_all_modifiers()
				end

				apply_modifier(self.enemy_pages[self.current_enemy_page][idx], self.game_gui.selected_entity)
			end
		elseif key == "-" then
			self.auto_send_interval = km.clamp(1, 1000, self.auto_send_interval - 1)
		elseif key == "=" then
			if shift then
				self.auto_send_interval = km.clamp(1, 1000, self.auto_send_interval + 1)
			else
				self.DBG_AUTO_SEND = not self.DBG_AUTO_SEND
				self.auto_send_list = {}
			end
		elseif key == "`" then
			self.DBG_ENEMY_PAGES = not self.DBG_ENEMY_PAGES
		elseif key == "[" then
			self.current_enemy_page = km.clamp(1, #self.enemy_pages, self.current_enemy_page - 1)
		elseif key == "]" then
			self.current_enemy_page = km.clamp(1, #self.enemy_pages, self.current_enemy_page + 1)
		elseif key == "a" then
			self.store.paused = not self.store.paused
		elseif key == "s" then
			self.store.step = true
		elseif key == "d" then
			if self.game_gui and self.game_gui.selected_entity then
				local e = self.game_gui.selected_entity

				if ctrl and shift and e.health then
					local damage = E:create_entity("damage")

					damage.value = e.health.hp
					damage.target_id = e.id
					damage.damage_type = bit.bor(DAMAGE_EAT)

					table.insert(self.store.damage_queue, damage)
				elseif shift and e.health then
					local damage = E:create_entity("damage")

					damage.value = math.floor(0.9 * e.health.hp - 1)
					damage.target_id = e.id

					table.insert(self.store.damage_queue, damage)
				elseif ctrl and e.health then
					e.health.hp = e.health.hp_max
				elseif e.health then
					local damage = E:create_entity("damage")

					damage.value = e.health.hp
					damage.target_id = e.id
					damage.damage_type = DAMAGE_TRUE

					table.insert(self.store.damage_queue, damage)
				end
			end
		elseif key == "f" then
			-- block empty
		elseif key == "g" then
			self.DBG_DRAW_GRID = not self.DBG_DRAW_GRID
			self.grid_canvas = nil
		elseif key == "h" then
			self.path_canvas = nil

			if not self.DBG_DRAW_PATHS then
				self.DBG_DRAW_PATHS = 1
			elseif self.DBG_DRAW_PATHS == 1 then
				self.DBG_DRAW_PATHS = 2
			else
				self.DBG_DRAW_PATHS = nil
			end
		elseif key == "j" then
			self.dbg_active_pi = km.zmod(self.dbg_active_pi + 1, #P.paths)
			self.path_canvas = nil
		elseif key == "l" then
			if shift then
				if self.store.lives > 1 then
					self.store.lives = km.clamp(1, 20, self.store.lives - 100)
				else
					self.store.lives = 0
				end
			else
				self.store.lives = self.store.lives + 100
			end

			if self.store.lives > 200 then
				self.store.lives = 1000
				self.store.game_outcome = {}
			elseif self.store.lives <= 20 then
				self.store.game_outcome = nil
			end
		elseif key == ";" then
			if shift then
				self.DBG_REMOVE_EXISTING_MODS = not self.DBG_REMOVE_EXISTING_MODS
			else
				self.dbg_use_random_subpath = not self.dbg_use_random_subpath
			end
		elseif key == "z" then
			if shift then
				self.DBG_TIME_MULT = km.clamp(1, 64, self.DBG_TIME_MULT / 2)
			else
				self.DBG_TIME_MULT = km.clamp(1, 64, self.DBG_TIME_MULT * 2)
			end
		elseif key == "x" then
			local heroes = table.filter(self.store.entities, function(_, e)
				return e.hero and not e.hero.stage_hero
			end)

			if heroes and #heroes > 0 then
				heroes[1].hero.xp_queued = 500
			end
		elseif key == "c" then
			if shift then
				self.DBG_DRAW_BULLET_TRAILS = not self.DBG_DRAW_BULLET_TRAILS
			else
				self.DBG_DRAW_CENTERS = not self.DBG_DRAW_CENTERS
				self.DBG_DRAW_CLICKABLE = not self.DBG_DRAW_CLICKABLE
			end
		elseif key == "v" then
			if shift then
				local storage = require("storage")
				local slot = storage:load_slot()

				if self.game_gui.window:get_child_by_id("bag_contents_view") then
					for _, v in pairs(self.game_gui.window:get_child_by_id("bag_contents_view").children) do
						v:enable()

						v:ci("bag_item_qty").text = 10
						slot.bag[v.item] = 10
					end
				end

				storage:save_slot(slot)
			else
				signal.emit("debug-ready-user-powers")
				signal.emit("debug-ready-plants-crystals")
			end
		elseif key == "b" then
			self.DBG_DRAW_TOWER_RANGE = not self.DBG_DRAW_TOWER_RANGE
			self.DBG_DRAW_UNIT_RANGE = not self.DBG_DRAW_UNIT_RANGE
			self.DBG_DRAW_RALLY_RANGES = not self.DBG_DRAW_RALLY_RANGES
			self.DBG_DRAW_SPECIAL_RANGES = not self.DBG_DRAW_SPECIAL_RANGES
		elseif key == "m" then
			if love.keyboard.isDown("rshift") or love.keyboard.isDown("lshift") then
				self.store.player_gold = self.store.player_gold - 1000
			else
				self.store.player_gold = self.store.player_gold + 1000
			end
		elseif key == "n" then
			if love.keyboard.isDown("rshift") or love.keyboard.isDown("lshift") then
				self.DBG_DRAW_NAV_MESH = not self.DBG_DRAW_NAV_MESH
			else
				self.store.force_next_wave = true
			end
		elseif key == "," then
			self.store._lap_start = self.store.tick_ts
			self.store._lap_stop = nil
		elseif key == "." then
			self.store._lap_stop = self.store.tick_ts
		elseif key == "f9" then
			GS.difficulty_enemy_speed_factor[self.store.level_difficulty] = GS.difficulty_enemy_speed_factor[self.store.level_difficulty] - 0.01

			log.debug(" decrement speed factor")
		elseif key == "f10" then
			GS.difficulty_enemy_speed_factor[self.store.level_difficulty] = GS.difficulty_enemy_speed_factor[self.store.level_difficulty] + 0.01

			log.debug(" increment speed factor")
		else
			return false
		end

		return true
	end
end

function game:draw_game()
	local frame_draw_params = RU.frame_draw_params
	local draw_frames_range = RU.draw_frames_range
	local gs = self.game_scale
	local rox, roy

	if self.camera then
		local c = self.camera

		c:clamp()

		local dox = c.x * c.zoom - self.screen_w / 2
		local doy = c.y * c.zoom - self.screen_h / 2

		rox, roy = -dox, -doy
		gs = gs * c.zoom
	else
		rox, roy = self.game_ref_origin.x, self.game_ref_origin.y
	end

	if self.store.world_offset then
		rox, roy = rox + self.store.world_offset.x, roy + self.store.world_offset.y
	end

	if self.DBG_DRAW_PATHS and not self.path_canvas then
		local node_size = 2
		local point_size = 3

		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		self.path_canvas = G.newCanvas()

		G.setCanvas(self.path_canvas)

		if self.DBG_DRAW_PATHS == 2 then
			for pi, p in ipairs(P.paths) do
				if pi == self.dbg_active_pi then
					local pw = P:path_width(pi)

					for ni, o in pairs(p[1]) do
						if P:is_node_valid(pi, ni) then
							G.setColor(0, 0, 255, 150)
							G.circle("fill", o.x, REF_H - o.y, pw, 16)
						end
					end
				end
			end
		end

		for pi, p in ipairs(P.paths) do
			for _, sp in pairs(p) do
				for ni, o in ipairs(sp) do
					if not P:is_node_valid(pi, ni) then
						G.setColor(255, 255, 0, 255)
						G.rectangle("fill", o.x - node_size, REF_H - o.y - node_size, 2 * node_size, 2 * node_size)
					else
						G.setColor(255, 255, 255, 255)
						G.circle("fill", o.x, REF_H - o.y, node_size, 6)
					end
				end
			end
		end

		for pi, p in ipairs(P.paths) do
			if pi == self.dbg_active_pi then
				local start_node = P:get_start_node(pi)
				local end_node = P:get_end_node(pi)
				local v_start_node = P:get_visible_start_node(pi)
				local v_end_node = P:get_visible_end_node(pi)
				local dp_node = P:get_defend_point_node(pi)

				log.debug("-- path color lines ------------------------------------------")

				for sp_i, sp in pairs(p) do
					for ni, o in ipairs(sp) do
						if sp_i == 3 and ni == dp_node then
							local p1 = p[1][ni]

							G.setColor(0, 0, 0, 255)
							G.setLineWidth(5)
							G.circle("fill", p1.x, REF_H - p1.y, 20, 5)
							log.debug("pi:%s ni:%s : %s (black)", pi, ni, "defend point")
						end

						if sp_i == 3 and (ni == start_node or ni == end_node) then
							local p2, p3 = p[2][ni], p[3][ni]

							G.setColor(255, 255, 255, 255)
							G.setLineWidth(5)
							G.line(p2.x, REF_H - p2.y, p3.x, REF_H - p3.y)
							log.debug("pi:%s ni:%s : %s (white)", pi, ni, ni == start_node and "start" or "end")
						end

						if sp_i == 3 and (ni == v_start_node + 0 or ni == v_end_node - 0) then
							local p2, p3 = p[2][ni], p[3][ni]

							G.setColor(255, 0, 0, 255)
							G.setLineWidth(3)
							G.line(p2.x, REF_H - p2.y, p3.x, REF_H - p3.y)
							log.debug("pi:%s ni:%s : %s (red)", pi, ni, ni == v_start_node and "visible start" or "visible end")
						end

						if sp_i == 3 and (ni == v_start_node + 10 or ni == v_end_node - 10) then
							local p2, p3 = p[2][ni], p[3][ni]

							G.setColor(0, 0, 255, 255)
							G.setLineWidth(3)
							G.line(p2.x, REF_H - p2.y, p3.x, REF_H - p3.y)
							log.debug("pi:%s ni:%s : vis - 10 (blue)", pi, ni)
						end

						if sp_i == 3 and (ni == v_start_node + 20 or ni == v_end_node - 20) then
							local p2, p3 = p[2][ni], p[3][ni]

							G.setColor(0, 0, 0)
							G.setColor(0, 255, 0, 255)
							G.setLineWidth(3)
							G.line(p2.x, REF_H - p2.y, p3.x, REF_H - p3.y)
							log.debug("pi:%s ni:%s : vis - 20 (green)", pi, ni)
						end

						G.setLineWidth(1)
						G.setColor(255, 0, 255, 255)
						G.rectangle("line", o.x - point_size, REF_H - o.y - point_size, 2 * point_size, 2 * point_size)
					end
				end
			end
		end

		if self.store.level and self.store.level.points_spawner and self.store.level.points_spawner.spawner_points then
			G.setColor(0, 0, 255, 255)
			G.setLineWidth(3)

			for _, p in pairs(self.store.level.points_spawner.spawner_points) do
				G.circle("fill", p.from.x, REF_H - p.from.y, 10, 8)
				G.line(p.from.x, REF_H - p.from.y, p.to.x, REF_H - p.to.y)
			end
		end

		if self.store.level then
			G.setColor(0, 0, 255, 255)

			for _, e in pairs(self.store.entities) do
				if e.graveyard and e.graveyard.spawn_pos then
					for _, p in pairs(e.graveyard.spawn_pos) do
						G.circle("fill", p.x, REF_H - p.y, 5, 4)
					end
				end
			end
		end

		G.setLineWidth(1)
		G.setColor(255, 255, 255, 255)
		G.setCanvas()
		G.pop()
	end

	if self.DBG_DRAW_GRID and not self.grid_canvas then
		G.push()
		G.translate(rox, REF_H * gs + roy)
		G.scale(gs, -gs)
		G.translate(GR.ox, GR.oy)

		self.grid_canvas = G.newCanvas()

		G.setCanvas(self.grid_canvas)

		for i = 1, #GR.grid do
			for j = 1, #GR.grid[i] do
				local t = GR.grid[i][j]

				G.setColor(GR.grid_colors[t] or {
					100,
					100,
					100
				})
				G.rectangle("fill", (i - 1) * GR.cell_size, (j - 1) * GR.cell_size, GR.cell_size, GR.cell_size)
			end
		end

		if GR.waypoints_cache and GR.waypoints_cache.path_c then
			G.setColor(GR.grid_colors.path)

			for _, n in pairs(GR.waypoints_cache.path_c) do
				G.rectangle("fill", (n.x - 0.5) * GR.cell_size, (n.y - 0.5) * GR.cell_size, GR.cell_size / 2, GR.cell_size / 2)
			end
		end

		if DEBUG_POINTS then
			G.setColor(GR.grid_colors.path)

			for _, n in pairs(DEBUG_POINTS) do
				G.rectangle("fill", (n.x - 0.5) * GR.cell_size, (n.y - 0.5) * GR.cell_size, GR.cell_size / 2, GR.cell_size / 2)
			end
		end

		G.setCanvas()
		G.setColor(255, 255, 255, 255)
		G.pop()
	end

	local last_idx

	G.push()
	G.translate(rox, roy)
	G.scale(gs, gs)

	last_idx = draw_frames_range(self.store.render_frames, 1, Z_GUI_DECALS - 1)

	G.pop()

	if self.DBG_DRAW_GRID then
		G.setColor(255, 255, 255, 100)
		G.draw(self.grid_canvas)
		G.setColor(255, 255, 255, 255)
	end

	if self.DBG_DRAW_RALLY_RANGES then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		for _, e in pairs(self.store.entities) do
			if e.barrack then
				local b = e.barrack
				local s = E:get_template(b.soldier_type)

				G.setColor(100, 100, 255, 100)

				if s.melee then
					local range = s.melee.range

					G.ellipse("fill", b.rally_pos.x, REF_H - b.rally_pos.y, range, range * ASPECT)
				end
			end
		end

		G.setColor(255, 255, 255, 255)
		G.pop()
	end

	if self.DBG_DRAW_SPECIAL_RANGES then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		for _, e in pairs(self.store.entities) do
			if e.custom_attack and e.custom_attack.range then
				G.setColor(100, 100, 255, 100)
				G.ellipse("fill", e.pos.x, REF_H - e.pos.y, e.custom_attack.range, e.custom_attack.range * ASPECT)
			end
		end

		for _, e in pairs(self.store.entities) do
			if e.aura and e.aura.damage_radius then
				G.setColor(100, 100, 255, 100)
				G.ellipse("fill", e.pos.x, REF_H - e.pos.y, e.aura.damage_radius, e.aura.damage_radius * ASPECT)
			end
		end

		G.setColor(255, 255, 255, 255)
		G.pop()
	end

	if self.DBG_DRAW_TOWER_RANGE then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		local e = game.game_gui.selected_entity or self.dbg_last_selected_entity

		if e then
			self.dbg_last_selected_entity = e

			local range = e.attacks and e.attacks.range

			if range then
				range = range * (e.attacks.prediction_range_factor or 1)

				local pos = e.pos

				if e.tower and e.tower.range_offset then
					pos = V.v(pos.x + e.tower.range_offset.x, pos.y + e.tower.range_offset.y)
				end

				G.setColor(100, 100, 255, 100)
				G.setLineWidth(3)
				G.ellipse("line", pos.x, REF_H - pos.y, range, range * ASPECT)

				if e.attacks and e.attacks.range_check_factor then
					local f = e.attacks.range_check_factor

					G.setColor(100, 100, 255, 60)
					G.setLineWidth(3)
					G.ellipse("line", pos.x, REF_H - pos.y, f * range, f * range * ASPECT)
				end
			end
		end

		G.setColor(255, 255, 255, 255)
		G.pop()
	end

	if self.DBG_DRAW_UNIT_RANGE then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		local e = game.game_gui.selected_entity or self.dbg_last_selected_entity

		if e then
			self.dbg_last_selected_entity = e

			local range, min_range

			if e.ranged then
				range = e.ranged.attacks[1].max_range
				min_range = e.ranged.attacks[1].min_range
			elseif e.melee and e.melee.range then
				range = e.melee.range
			elseif e.attacks and e.attacks.list[1] and e.attacks.list[1].max_range then
				range = e.attacks.list[1].max_range
				min_range = e.attacks.list[1].min_range
			end

			if range then
				G.setColor(100, 100, 255, 100)
				G.setLineWidth(3)
				G.ellipse("line", e.pos.x, REF_H - e.pos.y, range, range * ASPECT)
			end

			if min_range then
				G.setColor(50, 50, 255, 100)
				G.setLineWidth(2)
				G.ellipse("line", e.pos.x, REF_H - e.pos.y, min_range, min_range * ASPECT)
			end
		end

		G.setColor(255, 255, 255, 255)
		G.pop()
	end

	if self.DBG_DRAW_AURA_RANGE then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		for _, e in pairs(self.store.entities) do
			if e.aura and e.aura.radius then
				G.setColor(100, 100, 255, 100)
				G.setLineWidth(3)
				G.ellipse("line", e.pos.x, REF_H - e.pos.y, e.aura.radius, e.aura.radius * ASPECT)
			end
		end

		G.setColor(255, 255, 255, 255)
		G.pop()
	end

	G.push()
	G.translate(rox, roy)
	G.scale(gs, gs)

	last_idx = draw_frames_range(self.store.render_frames, last_idx + 1, Z_SCREEN_FIXED - 1)

	G.pop()

	if self.DBG_DRAW_PATHS then
		G.setColor(255, 255, 255, 100)
		G.draw(self.path_canvas)
		G.setColor(255, 255, 255, 255)
	end

	G.push()
	G.translate(self.game_ref_origin.x, self.game_ref_origin.y)
	G.scale(self.game_scale, self.game_scale)

	last_idx = draw_frames_range(self.store.render_frames, last_idx + 1, Z_GUI - 1)

	G.pop()
	self.game_gui.window:draw_child(self.game_gui.layer_gui)

	if self.DBG_DRAW_CENTERS then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		for _, e in pairs(self.store.entities) do
			if e.pos and e.bullet then
				G.setLineWidth(1)
				G.setColor(200, 200, 0, 200)
				G.line(e.pos.x - 1, REF_H - e.pos.y - 1, e.pos.x + 1, REF_H - e.pos.y + 1)
				G.line(e.pos.x - 1, REF_H - e.pos.y + 1, e.pos.x + 1, REF_H - e.pos.y - 1)
			elseif e.pos and not e.bullet and not e.decal then
				G.setColor(0, 0, 200, 200)
				G.rectangle("fill", e.pos.x - 1, REF_H - e.pos.y - 4, 2, 8)
				G.rectangle("fill", e.pos.x - 4, REF_H - e.pos.y - 1, 8, 2)
			end
		end

		G.pop()
		G.setColor(255, 255, 255, 255)
	end

	if self.DBG_DRAW_CLICKABLE then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)

		for _, e in pairs(self.store.entities) do
			if e.ui then
				G.setColor(255, 255, 0, 70)

				local rect = e.ui.click_rect

				G.rectangle("fill", e.pos.x + rect.pos.x, REF_H - (e.pos.y + rect.pos.y), rect.size.x, -rect.size.y)
			end
		end

		G.pop()
		G.setColor(255, 255, 255, 255)
	end

	if self.DBG_DRAW_NAV_MESH then
		G.push()
		G.translate(rox, roy)
		G.scale(gs, gs)
		G.setFont(F:f("DroidSansMono", 18))

		local towers = {}

		for _, e in pairs(self.store.entities) do
			if e.tower and e.tower.holder_id then
				towers[tonumber(e.tower.holder_id)] = e

				G.setColor(0, 0, 0, 255)
				G.print(e.tower.holder_id, e.pos.x + 5, REF_H - e.pos.y - 8)
				G.setColor(202, 202, 0, 255)
				G.print(e.tower.holder_id, e.pos.x + 5 - 2, REF_H - e.pos.y - 8 - 2)
			end
		end

		G.setColor(0, 100, 255, 255)
		G.setLineWidth(2)
		G.translate(0, -10)

		local ox, oy = 40, 15
		local ax, ay = 40, 15

		for h_id, row in pairs(self.store.level.nav_mesh) do
			local e = towers[h_id]

			if not e then
				-- block empty
			else
				local oe = towers[row[1]]

				if oe then
					G.line(e.pos.x + ox, REF_H - e.pos.y, oe.pos.x - ax, REF_H - oe.pos.y)
				end

				oe = towers[row[2]]

				if oe then
					G.line(e.pos.x, REF_H - e.pos.y - oy, oe.pos.x, REF_H - oe.pos.y + ay)
				end

				oe = towers[row[3]]

				if oe then
					G.line(e.pos.x - ox, REF_H - e.pos.y, oe.pos.x + ax, REF_H - oe.pos.y)
				end

				oe = towers[row[4]]

				if oe then
					G.line(e.pos.x, REF_H - e.pos.y + oy, oe.pos.x, REF_H - oe.pos.y - ay)
				end
			end
		end

		local s2 = 10
		local s3 = 15

		G.setColor(0, 0, 200, 255)

		for h_id, row in pairs(self.store.level.nav_mesh) do
			local e = towers[h_id]

			if not e then
				-- block empty
			else
				for i = 1, 4 do
					local oe = towers[row[i]]

					if oe then
						local tx, ty, ta, a, r

						if i == 1 then
							tx, ty = e.pos.x + ox, REF_H - e.pos.y
							a, r = V.toPolar(oe.pos.x - ax - (e.pos.x + ox), REF_H - oe.pos.y - (REF_H - e.pos.y))
						elseif i == 2 then
							tx, ty = e.pos.x, REF_H - e.pos.y - oy
							a, r = V.toPolar(oe.pos.x - e.pos.x, REF_H - oe.pos.y + ay - (REF_H - e.pos.y - oy))
						elseif i == 3 then
							a, r = V.toPolar(oe.pos.x + ax - (e.pos.x - ox), REF_H - oe.pos.y - (REF_H - e.pos.y))
							tx, ty = e.pos.x - ox, REF_H - e.pos.y
						else
							a, r = V.toPolar(oe.pos.x - e.pos.x, REF_H - oe.pos.y - ay - (REF_H - e.pos.y + oy))
							tx, ty = e.pos.x, REF_H - e.pos.y + oy
						end

						if a then
							G.push()
							G.translate(tx, ty)
							G.rotate(a)
							G.translate(s3, 0)
							G.polygon("fill", s2, 0, 0, s2, 0, -s2)
							G.pop()
						end
					end
				end
			end
		end

		G.pop()
		G.setColor(255, 255, 255, 255)
	end

	if self.DBG_DRAW_BULLET_TRAILS then
		G.push()
		G.scale(gs, gs)
		G.translate(rox, roy)

		if not self.dbg_bullet_canvas then
			self.dbg_bullet_canvas = G.newCanvas()
		end

		G.setCanvas(self.dbg_bullet_canvas)

		for _, e in pairs(self.store.entities) do
			if e.bullet and e.bullet.from and e.bullet.to and (not self.DBG_DRAW_BULLET_TRAILS_SOURCE or e.bullet.source_id == self.DBG_DRAW_BULLET_TRAILS_SOURCE) then
				G.setColor(0, 0, 255, 255)
				G.circle("fill", e.bullet.from.x, REF_H - e.bullet.from.y, 4, 3)
				G.circle("fill", e.bullet.to.x, REF_H - e.bullet.to.y, 4, 5)
				G.setColor(0, 255, 100, 255)
				G.circle("fill", e.pos.x, REF_H - e.pos.y, 1, 6)
			end
		end

		G.setCanvas()
		G.scale(gs, gs)
		G.pop()
		G.setColor(255, 255, 255, 200)
		G.draw(self.dbg_bullet_canvas)
		G.setColor(255, 255, 255, 255)
	elseif self.dbg_bullet_canvas then
		self.dbg_bullet_canvas = nil
	end

	if self.DBG_ENEMY_PAGES then
		game:draw_enemy_pages()
	end
end

return game
