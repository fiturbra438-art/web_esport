<template>
  <div v-if="auth.role !== 'admin'" class="page">
    <div class="empty-state" style="max-width: 480px; margin: 48px auto;">
      <div>
        <AppIcon name="shield" :size="32" />
      </div>
      <h3>Akses Ditolak (403)</h3>
      <p>
        Halaman Control Center Admin hanya dapat diakses oleh akun dengan role <strong>admin</strong>.
      </p>
      <button class="btn primary" style="margin-top: 16px;" @click="router.push('/')">
        Kembali ke Dashboard Player
      </button>
    </div>
  </div>

  <div v-else class="page admin-page" @click="openMenuId = null">
    <div class="page-sticky-header">
      <section class="admin-welcome" id="admin-overview">
      <div>
        <span class="eyebrow">
          <i /> CONTROL CENTER (ROLE: {{ (auth.role || 'USER').toUpperCase() }})
        </span>
        <h2>
          KENDALIKAN <em>ARENA.</em>
        </h2>
        <p>Buat turnamen Squad vs Squad, Single Player 1v1, atau Battle Royale — atur bracket, jadwal main, skor, hingga klasemen poin.</p>
      </div>
      <div class="admin-actions">
        <button
          v-if="managedTournament"
          class="btn ghost"
          @click="openGenerateModal"
        >
          <AppIcon name="bolt" />
          {{ managedTournament.match_format === 'battle_royale' ? 'Buat Lobby BR' : 'Auto Bracket' }}
        </button>
        <button
          v-if="managedTournament"
          class="btn ghost"
          @click="openCreateMatchModal"
        >
          <AppIcon name="swords" /> Tambah Match
        </button>
        <button class="btn primary" @click="openCreateTournamentModal">
          <AppIcon name="plus" /> Buat Turnamen
        </button>
      </div>
    </section>

    <section class="stats-grid admin-stats">
      <article
        v-for="(item, i) in stats"
        :key="item.label"
        class="stat-card"
      >
        <div :class="`stat-icon c${i}`">
          <AppIcon :name="item.icon" />
        </div>
        <span>{{ item.label }}</span>
        <strong>{{ item.value }}</strong>
        <small>{{ item.meta }}</small>
      </article>
    </section>
    </div>

    <!-- 2-COLUMN ADMIN GRID: DAFTAR TURNAMEN (KIRI) + JADWAL HARI INI (KANAN) -->
    <section class="admin-grid" style="margin-top: 22px;">
      <!-- LEFT: MANAGEMENT / DAFTAR TURNAMEN -->
      <div class="admin-grid-main">
        <SectionTitle kicker="MANAGEMENT" title="Daftar Turnamen">
          <template #action>
            <div class="section-actions">
              <button
                type="button"
                class="manage-all-teams"
                title="Kelola Semua Tim"
                @click="modal = 'all-teams'"
              >
                <AppIcon name="users" :size="15" />
                <span>Kelola Semua Tim</span>
              </button>
              <button
                type="button"
                class="text-btn add-tourney-link"
                @click="openCreateTournamentModal"
              >
                <AppIcon name="plus" :size="15" /> Tambah Baru
              </button>
            </div>
          </template>
        </SectionTitle>

        <div v-if="tournaments.length > 0" class="table-card admin-table-card">
          <div class="table-head admin-compact-grid">
            <span>TURNAMEN</span>
            <span>KAPASITAS</span>
            <span>STATUS</span>
            <span style="text-align: right;">AKSI</span>
          </div>
          <div
            v-for="t in tournaments"
            :key="t.id"
            :class="[
              'table-row admin-compact-grid',
              { 'row-selected': managedTournamentId === t.id, 'menu-active': openMenuId === t.id }
            ]"
            @click="selectManagedTournament(t.id, false)"
          >
            <div>
              <img
                v-if="t.poster_image"
                class="game-logo poster-thumb"
                :src="t.poster_image"
                alt=""
              />
              <span v-else class="game-logo">
                {{ monogramOf(t.name) }}
              </span>
              <p>
                <strong>{{ t.name }}</strong>
                <small>{{ formatTournamentMode(t).toUpperCase() }}</small>
              </p>
            </div>
            <span>
              {{ t.total_slots - t.available_slots }} / {{ t.total_slots }} {{ participantUnit(t).toUpperCase() }}
            </span>
            <StatusBadge :tone="statusTone(t.status)">
              {{ statusLabel(t.status) }}
            </StatusBadge>
            <div class="table-actions" @click.stop>
              <button
                type="button"
                class="danger-icon"
                :aria-label="`Hapus ${t.name}`"
                title="Hapus Turnamen"
                @click="handleDeleteTournament(t.name)"
              >
                <AppIcon name="trash" :size="16" />
              </button>
              <button
                type="button"
                :class="['icon-btn menu-trigger-btn', { active: openMenuId === t.id }]"
                :aria-label="`Aksi lainnya untuk ${t.name}`"
                :aria-expanded="openMenuId === t.id"
                title="Aksi Turnamen"
                @click="toggleTournamentMenu(t.id)"
              >
                <AppIcon name="more" :size="17" />
              </button>

              <!-- FLOATING TOURNAMENT ACTION POPOVER -->
              <transition name="dropdown-pop">
                <div
                  v-if="openMenuId === t.id"
                  class="tournament-menu"
                  role="menu"
                  @click.stop
                >
                  <div class="tournament-menu-head">
                    <span>AKSI TURNAMEN</span>
                    <strong>{{ t.name }}</strong>
                  </div>

                  <div class="tournament-menu-group">
                    <button
                      type="button"
                      role="menuitem"
                      @click="openMenuId = null; openEditTournamentModal(t)"
                    >
                      <AppIcon name="grid" :size="15" />
                      <span>Edit detail</span>
                    </button>
                    <button
                      type="button"
                      role="menuitem"
                      @click="openTournamentParticipants(t.id)"
                    >
                      <AppIcon name="users" :size="15" />
                      <span>Kelola {{ t.participant_type === 'solo' ? 'peserta solo' : 'tim peserta' }}</span>
                    </button>
                    <button
                      type="button"
                      role="menuitem"
                      @click="openTournamentMatches(t.id)"
                    >
                      <AppIcon name="calendar" :size="15" />
                      <span>Atur jadwal &amp; match</span>
                    </button>
                    <button
                      type="button"
                      role="menuitem"
                      :disabled="loading"
                      @click="handleDuplicateTournament(t)"
                    >
                      <AppIcon name="plus" :size="15" />
                      <span>Duplikat turnamen</span>
                    </button>
                  </div>

                  <div class="tournament-menu-divider" />

                  <div class="tournament-menu-status">
                    <span class="menu-section-label">UBAH STATUS</span>
                    <button
                      v-for="opt in STATUS_OPTIONS"
                      :key="opt.value"
                      type="button"
                      role="menuitemradio"
                      :aria-checked="(t.status || 'open') === opt.value"
                      :class="['status-menu-item', { active: (t.status || 'open') === opt.value }]"
                      @click="handleQuickStatusChange(t, opt.value)"
                    >
                      <i :class="['status-dot', opt.dotClass]" />
                      <span>{{ opt.label }}</span>
                      <AppIcon
                        v-if="(t.status || 'open') === opt.value"
                        name="check"
                        :size="14"
                        class="status-check"
                      />
                    </button>
                  </div>

                  <div class="tournament-menu-divider" />

                  <button
                    type="button"
                    role="menuitem"
                    class="tournament-menu-archive"
                    @click="handleQuickStatusChange(t, (t.status || 'open') === 'closed' ? 'open' : 'closed')"
                  >
                    <AppIcon name="shield" :size="15" />
                    <span>{{ (t.status || 'open') === 'closed' ? 'Buka kembali turnamen' : 'Arsipkan turnamen' }}</span>
                  </button>
                </div>
              </transition>
            </div>
          </div>
        </div>

        <div v-else class="empty-state">
          <div>
            <AppIcon name="trophy" :size="30" />
          </div>
          <h3>Anda belum membuat turnamen</h3>
          <p>Halaman ini hanya menampilkan turnamen yang dibuat oleh akun Anda. Klik "+ Tambah Baru" di atas untuk memulai.</p>
        </div>
      </div>

      <!-- RIGHT: TODAY / JADWAL HARI INI -->
      <aside class="admin-grid-side">
        <SectionTitle kicker="TODAY" title="Jadwal Hari Ini" />
        <div class="timeline admin-timeline-card">
          <template v-if="timelineMatches.length > 0">
            <div
              v-for="(m, idx) in timelineMatches"
              :key="m.id"
              class="timeline-row"
              @click="openMatchResultFromTimeline(m)"
            >
              <div>
                <strong>{{ m.schedule_time ? m.schedule_time.slice(11, 16) : 'TBD' }}</strong>
                <span>{{ m.schedule_time ? 'WIB' : `R${m.round_number}` }}</span>
              </div>
              <i :class="{ live: m.status !== 'completed' && idx === 0 }" />
              <p>
                <span>
                  {{ m.match_format === 'battle_royale' ? `LOBBY #${m.id}` : `MATCH #${m.id} • BO${m.best_of || 1}` }}
                </span>
                <strong v-if="m.match_format === 'battle_royale'">
                  {{ (m.lobby_name || `Match Lobby #${m.id}`).toUpperCase() }}
                </strong>
                <strong v-else>
                  {{ (m.team1_name || 'TBD').toUpperCase() }} <em>vs</em> {{ (m.team2_name || 'TBD').toUpperCase() }}
                </strong>
                <small :class="{ 'is-live': m.status !== 'completed' && idx === 0 }">
                  <template v-if="m.status === 'completed'">
                    Selesai • Juara: {{ m.winner_name || '-' }}
                  </template>
                  <template v-else-if="idx === 0">
                    Sedang berlangsung • {{ m.tournamentName }}
                  </template>
                  <template v-else>
                    Belum dimulai • {{ m.tournamentName }}
                  </template>
                </small>
              </p>
              <button
                type="button"
                class="icon-btn"
                title="Atur Jadwal Match"
                aria-label="Atur Jadwal Match"
                @click.stop="openScheduleFromTimeline(m)"
              >
                <AppIcon name="calendar" :size="15" />
              </button>
            </div>
          </template>

          <div v-else class="timeline-empty">
            <AppIcon name="calendar" :size="22" />
            <p>Belum ada jadwal pertandingan. Tambah match atau generate bracket untuk mengisi timeline.</p>
          </div>

          <button
            type="button"
            class="timeline-add"
            :disabled="!managedTournament"
            @click="openCreateMatchModal"
          >
            <AppIcon name="plus" :size="14" /> Tambah pertandingan
          </button>
        </div>
      </aside>
    </section>

    <!-- MATCH & BRACKET MANAGER WORKSPACE -->
    <section v-if="managedTournament" id="admin-match-manager" class="match-manager-section">
      <div class="match-manager-head">
        <div>
          <span class="eyebrow">
            <i /> PENGATUR PERTANDINGAN
          </span>
          <h3>{{ managedTournament.name }}</h3>
          <div class="manager-meta-row">
            <span :class="['mode-chip', managedTournament.match_format]">
              {{ formatTournamentMode(managedTournament) }}
            </span>
            <small>
              {{ managedParticipants.length }} / {{ managedTournament.total_slots }} {{ participantUnit(managedTournament) }} terdaftar
            </small>
            <small>• {{ managedMatches.length }} Pertandingan</small>
          </div>
        </div>

        <div class="manager-head-actions">
          <button class="btn ghost" @click="openGenerateModal">
            <AppIcon name="bolt" :size="15" />
            {{ managedTournament.match_format === 'battle_royale' ? 'Buat Lobby Cepat' : 'Auto-Generate Bracket' }}
          </button>
          <button class="btn primary" @click="openCreateMatchModal">
            <AppIcon name="plus" :size="15" />
            {{ managedTournament.match_format === 'battle_royale' ? 'Tambah Lobby Custom' : 'Tambah Match Manual' }}
          </button>
        </div>
      </div>

      <!-- MANAGER TABS -->
      <div class="manager-tabs" role="tablist">
        <button
          type="button"
          role="tab"
          :aria-selected="managerTab === 'matches'"
          :class="{ active: managerTab === 'matches' }"
          @click="managerTab = 'matches'"
        >
          <AppIcon name="swords" :size="14" />
          {{ managedTournament.match_format === 'battle_royale' ? 'Daftar Lobby' : 'Daftar Match' }}
          <span>{{ managedMatches.length }}</span>
        </button>
        <button
          type="button"
          role="tab"
          :aria-selected="managerTab === 'leaderboard'"
          :class="{ active: managerTab === 'leaderboard' }"
          @click="managerTab = 'leaderboard'"
        >
          <AppIcon name="trophy" :size="14" />
          Klasemen Poin
          <span>{{ managedLeaderboard.length }}</span>
        </button>
        <button
          type="button"
          role="tab"
          :aria-selected="managerTab === 'participants'"
          :class="{ active: managerTab === 'participants' }"
          @click="managerTab = 'participants'"
        >
          <AppIcon name="users" :size="14" />
          Peserta Terdaftar
          <span>{{ managedParticipants.length }}</span>
        </button>
      </div>

      <!-- TAB 1: MATCHES LIST -->
      <div v-if="managerTab === 'matches'" class="manager-body">
        <div v-if="managerLoading" class="schedule-loading" style="min-height: 140px;">
          <div class="loading-spinner" />
          <p>Memuat daftar pertandingan...</p>
        </div>

        <div v-else-if="managedMatches.length > 0" class="admin-matches-list">
          <article
            v-for="m in managedMatches"
            :key="m.id"
            :class="['admin-match-card', { completed: m.status === 'completed' }]"
          >
            <div class="admin-match-top">
              <div class="admin-match-badges">
                <span class="match-code-tag">MATCH #{{ m.id }}</span>
                <span class="round-chip">Ronde {{ m.round_number }}</span>
                <span v-if="m.match_format !== 'battle_royale'" class="bo-chip">
                  BO{{ m.best_of || 1 }}
                </span>
                <span v-else class="bo-chip br">
                  LOBBY BR ({{ m.lobby_results.length }} peserta)
                </span>
                <span class="admin-match-time">
                  <AppIcon name="clock" :size="13" />
                  {{ m.schedule_time ? formatScheduleDisplay(m.schedule_time) : 'Jadwal belum diatur' }}
                </span>
              </div>
              <StatusBadge :tone="m.status === 'completed' ? 'blue' : 'orange'">
                {{ m.status === 'completed' ? 'Selesai' : (m.status || 'Terjadwal') }}
              </StatusBadge>
            </div>

            <!-- H2H MATCH BODY -->
            <div v-if="m.match_format !== 'battle_royale'" class="admin-h2h-body">
              <div :class="['admin-h2h-side', { win: m.winner_name && m.winner_name === m.team1_name }]">
                <AppIcon v-if="m.winner_name && m.winner_name === m.team1_name" name="crown" :size="14" />
                <strong>{{ m.team1_name || 'TBD' }}</strong>
              </div>
              <div class="admin-h2h-score">
                <b>{{ m.score_a }}</b>
                <span>:</span>
                <b>{{ m.score_b }}</b>
              </div>
              <div :class="['admin-h2h-side right', { win: m.winner_name && m.winner_name === m.team2_name }]">
                <strong>{{ m.team2_name || 'TBD' }}</strong>
                <AppIcon v-if="m.winner_name && m.winner_name === m.team2_name" name="crown" :size="14" />
              </div>
            </div>

            <!-- BATTLE ROYALE LOBBY BODY -->
            <div v-else class="admin-br-body">
              <div class="admin-br-title">
                <strong>{{ m.lobby_name || `Match Lobby #${m.id}` }}</strong>
                <small v-if="m.winner_name">
                  Juara Lobby (#1): <b>{{ m.winner_name }}</b>
                </small>
                <small v-else>
                  Belum ada hasil tercatat • Klik "Input Poin Lobby" setelah match selesai
                </small>
              </div>
              <div v-if="m.status === 'completed' && m.lobby_results.length > 0" class="br-top-pills">
                <span
                  v-for="r in m.lobby_results.slice(0, 3)"
                  :key="r.participant_id"
                  :class="['br-rank-pill', `r${r.placement || 0}`]"
                >
                  <b>#{{ r.placement || '-' }}</b> {{ r.name }}
                  <em>{{ r.total_points }} pts ({{ r.kills }}K)</em>
                </span>
              </div>
            </div>

            <!-- MATCH ACTIONS -->
            <div class="admin-match-actions">
              <button
                type="button"
                class="btn ghost compact-btn"
                @click="openScheduleModal(m)"
              >
                <AppIcon name="clock" :size="14" /> Atur Jadwal
              </button>
              <button
                v-if="m.match_format !== 'battle_royale'"
                type="button"
                class="btn primary compact-btn"
                @click="openH2hResultModal(m)"
              >
                <AppIcon name="crown" :size="14" />
                {{ m.status === 'completed' ? 'Ubah Skor & Pemenang' : 'Input Skor & Pemenang' }}
              </button>
              <button
                v-else
                type="button"
                class="btn primary compact-btn"
                @click="openBrResultModal(m)"
              >
                <AppIcon name="trophy" :size="14" />
                {{ m.status === 'completed' ? 'Edit Poin Lobby' : 'Input Poin Lobby' }}
              </button>
              <button
                type="button"
                class="danger-icon"
                title="Hapus Match"
                aria-label="Hapus Match"
                @click="handleDeleteMatch(m.id)"
              >
                <AppIcon name="trash" :size="15" />
              </button>
            </div>
          </article>
        </div>

        <div v-else class="empty-state" style="min-height: 170px; margin-top: 8px;">
          <div>
            <AppIcon name="swords" :size="26" />
          </div>
          <h3>Belum ada pertandingan pada turnamen ini</h3>
          <p v-if="managedParticipants.length < 2">
            Tunggu minimal 2 {{ participantUnit(managedTournament).toLowerCase() }} mendaftar agar dapat menyusun bracket atau lobby.
          </p>
          <p v-else>
            Klik "{{ managedTournament.match_format === 'battle_royale' ? 'Buat Lobby Cepat' : 'Auto-Generate Bracket' }}" atau "Tambah Match" untuk mulai menyusun jadwal.
          </p>
        </div>
      </div>

      <!-- TAB 2: LEADERBOARD -->
      <div v-else-if="managerTab === 'leaderboard'" class="manager-body">
        <div v-if="managedLeaderboard.length > 0" class="leaderboard-table-wrap">
          <table class="leaderboard-table">
            <thead>
              <tr>
                <th>RANK</th>
                <th>{{ participantUnit(managedTournament).toUpperCase() }}</th>
                <th>MAIN</th>
                <th>{{ managedTournament.match_format === 'battle_royale' ? 'WWCD (#1)' : 'MENANG' }}</th>
                <template v-if="managedTournament.match_format === 'battle_royale'">
                  <th>KILLS</th>
                  <th>PLACE PTS</th>
                  <th>KILL PTS</th>
                </template>
                <th>TOTAL POIN</th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="row in managedLeaderboard"
                :key="row.participant_id"
                :class="{ 'top-rank': row.rank <= 3 }"
              >
                <td>
                  <span :class="['rank-badge', `r${row.rank}`]">#{{ row.rank }}</span>
                </td>
                <td><strong>{{ row.participant_name }}</strong></td>
                <td>{{ row.matches_played }}</td>
                <td>{{ row.wins }}</td>
                <template v-if="managedTournament.match_format === 'battle_royale'">
                  <td>{{ row.total_kills }}</td>
                  <td>{{ row.placement_points }}</td>
                  <td>{{ row.kill_points }}</td>
                </template>
                <td class="pts-col"><strong>{{ row.total_points }}</strong></td>
              </tr>
            </tbody>
          </table>
        </div>
        <div v-else class="empty-state" style="min-height: 150px; margin-top: 8px;">
          <div>
            <AppIcon name="trophy" :size="26" />
          </div>
          <h3>Belum ada data klasemen</h3>
          <p>Klasemen otomatis terisi setelah peserta mendaftar dan hasil pertandingan dicatat.</p>
        </div>
      </div>

      <!-- TAB 3: PARTICIPANTS -->
      <div v-else class="manager-body">
        <div v-if="managedParticipants.length > 0" class="roster-list" style="margin-top: 4px;">
          <article
            v-for="(p, idx) in managedParticipants"
            :key="p.team_id"
            class="roster-row"
          >
            <div :class="`avatar large av${idx % 4}`">
              {{ p.team_name.slice(0, 2).toUpperCase() }}
            </div>
            <div class="member-name">
              <strong>{{ p.team_name }}</strong>
              <small v-if="managedTournament.participant_type === 'solo'">
                Solo Player • MMR {{ p.mmr_point ?? 1000 }}
              </small>
              <small v-else>
                Kapten: {{ p.captain_username || '-' }}
              </small>
            </div>
            <div class="member-role">
              <span>TERDAFTAR</span>
              <strong>{{ p.registered_at.slice(0, 10) }}</strong>
            </div>
            <StatusBadge tone="green">Siap Main</StatusBadge>
          </article>
        </div>
        <div v-else class="empty-state" style="min-height: 150px; margin-top: 8px;">
          <div>
            <AppIcon name="users" :size="26" />
          </div>
          <h3>Belum ada {{ participantUnit(managedTournament).toLowerCase() }} terdaftar</h3>
          <p>Peserta dapat mendaftar melalui halaman Turnamen.</p>
        </div>
      </div>
    </section>

    <!-- MODAL KELOLA SEMUA TIM -->
    <ModalDialog v-if="modal === 'all-teams'" title="Daftar Semua Tim Terdaftar" wide @close="modal = null">
      <p class="modal-copy">
        Total <strong>{{ teams.length }} tim</strong> aktif di platform Arena Core.
      </p>
      <input
        v-model="teamSearch"
        class="input"
        placeholder="Cari nama tim atau kapten..."
        style="margin-bottom: 14px;"
      />
      <div v-if="filteredTeams.length > 0" class="roster-list" style="max-height: 360px; overflow-y: auto;">
        <article v-for="(tm, idx) in filteredTeams" :key="tm.id" class="roster-row">
          <div :class="`avatar large av${idx % 4}`">
            {{ tm.name.slice(0, 2).toUpperCase() }}
          </div>
          <div class="member-name">
            <strong>{{ tm.name }}</strong>
            <small>Kapten: {{ tm.captain_username || '-' }}</small>
          </div>
          <div class="member-role">
            <span>ANGGOTA</span>
            <strong>{{ tm.member_count }} Pemain</strong>
          </div>
          <StatusBadge tone="purple">ID #{{ tm.id }}</StatusBadge>
        </article>
      </div>
      <div v-else class="empty-state" style="min-height: 140px;">
        <p>Tidak ada tim yang sesuai dengan pencarian.</p>
      </div>
    </ModalDialog>

    <!-- MODAL CREATE TOURNAMENT -->
    <ModalDialog v-if="modal === 'tournament'" title="Buat Turnamen Baru" @close="closeTournamentModal">
      <form @submit.prevent="handleCreateTournament">
        <label class="field-label">NAMA TURNAMEN</label>
        <input
          v-model="newTourneyName"
          class="input"
          required
          placeholder="Contoh: PUBG MOBILE PRO LEAGUE 2026"
        />

        <label class="field-label">FORMAT PERMAINAN</label>
        <div class="format-selector-grid">
          <button
            type="button"
            :class="['format-option', { active: newTourneyFormat === 'squad_vs_squad' }]"
            @click="selectNewFormat('squad_vs_squad')"
          >
            <AppIcon name="users" :size="16" />
            <strong>Squad vs Squad</strong>
            <small>Tim vs Tim (BO1/3/5)</small>
          </button>
          <button
            type="button"
            :class="['format-option', { active: newTourneyFormat === 'single_player' }]"
            @click="selectNewFormat('single_player')"
          >
            <AppIcon name="user" :size="16" />
            <strong>Single Player</strong>
            <small>Solo 1v1 tanpa tim</small>
          </button>
          <button
            type="button"
            :class="['format-option', { active: newTourneyFormat === 'battle_royale' }]"
            @click="selectNewFormat('battle_royale')"
          >
            <AppIcon name="trophy" :size="16" />
            <strong>Battle Royale</strong>
            <small>Lobby &amp; Poin Rank+Kill</small>
          </button>
        </div>

        <template v-if="newTourneyFormat === 'battle_royale'">
          <label class="field-label">MODE PESERTA BATTLE ROYALE</label>
          <div class="submode-toggle">
            <button
              type="button"
              :class="{ active: newTourneyParticipantType === 'team' }"
              @click="newTourneyParticipantType = 'team'; newTourneyTeamSize = 4"
            >
              BR Squad (Tim)
            </button>
            <button
              type="button"
              :class="{ active: newTourneyParticipantType === 'solo' }"
              @click="newTourneyParticipantType = 'solo'; newTourneyTeamSize = 1"
            >
              BR Solo (Individu)
            </button>
          </div>
        </template>

        <div class="split-fields">
          <div>
            <label class="field-label">
              {{ newTourneyParticipantType === 'solo' ? 'KUOTA PEMAIN SOLO' : 'KUOTA MAKSIMAL TIM' }}
            </label>
            <input
              v-model.number="newTourneySlots"
              class="input"
              type="number"
              min="2"
              max="100"
              required
            />
          </div>
          <div v-if="newTourneyParticipantType === 'team'">
            <label class="field-label">UKURAN TIM (PEMAIN)</label>
            <input
              v-model.number="newTourneyTeamSize"
              class="input"
              type="number"
              min="2"
              max="20"
              required
            />
          </div>
        </div>

        <label class="field-label" for="new-tournament-description">KETERANGAN / DESKRIPSI (OPSIONAL)</label>
        <textarea
          id="new-tournament-description"
          v-model="newTourneyDescription"
          class="input textarea-input"
          rows="3"
          maxlength="2000"
          placeholder="Contoh: Total hadiah Rp 25 juta, jadwal check-in 19.00 WIB, aturan map, kontak panitia..."
        />
        <small class="poster-help" style="display: block; text-align: right; margin-top: 4px;">
          {{ newTourneyDescription.length }} / 2000 karakter
        </small>

        <label class="field-label" for="tournament-poster">POSTER TURNAMEN (OPSIONAL)</label>
        <div class="poster-picker">
          <input
            id="tournament-poster"
            class="poster-file-input"
            type="file"
            accept="image/png,image/jpeg,image/webp"
            aria-describedby="tournament-poster-help"
            :disabled="posterProcessing"
            @change="handlePosterFile"
          />
          <small class="poster-help" id="tournament-poster-help">PNG, JPG, atau WEBP; maksimal 1,5 MB setelah diproses.</small>
          <img v-if="newTourneyPoster" :src="newTourneyPoster" alt="Pratinjau poster turnamen" />
          <label
            v-else
            for="tournament-poster"
            class="poster-picker-empty"
            :class="{ disabled: posterProcessing }"
          >
            <AppIcon name="plus" :size="20" />
            <span>{{ posterProcessing ? 'Memproses gambar...' : 'Klik untuk unggah poster' }}</span>
          </label>
          <div class="poster-picker-actions">
            <label
              for="tournament-poster"
              class="btn ghost poster-file-btn"
              :class="{ disabled: posterProcessing }"
            >
              <AppIcon name="plus" :size="15" />
              {{ posterProcessing ? 'Memproses...' : newTourneyPoster ? 'Ganti Gambar' : 'Pilih Gambar' }}
            </label>
            <button
              v-if="newTourneyPoster || posterError"
              type="button"
              class="danger-icon"
              title="Hapus poster"
              aria-label="Hapus poster"
              @click="clearPoster"
            >
              <AppIcon name="trash" :size="16" />
            </button>
          </div>
          <small v-if="posterError" class="poster-error">{{ posterError }}</small>
        </div>
        <button
          class="btn primary full"
          type="submit"
          :disabled="loading || posterProcessing"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Buat Turnamen Baru' }} <AppIcon name="arrow" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL EDIT TOURNAMENT -->
    <ModalDialog v-if="modal === 'edit-tournament'" title="Edit Turnamen" @close="closeEditTournamentModal">
      <form @submit.prevent="handleUpdateTournament">
        <label class="field-label">NAMA TURNAMEN</label>
        <input
          v-model="editTourneyName"
          class="input"
          required
          placeholder="Nama turnamen"
        />

        <label class="field-label">FORMAT PERMAINAN</label>
        <div class="format-selector-grid">
          <button
            type="button"
            :class="['format-option', { active: editTourneyFormat === 'squad_vs_squad' }]"
            @click="selectEditFormat('squad_vs_squad')"
          >
            <AppIcon name="users" :size="15" />
            <strong>Squad vs Squad</strong>
          </button>
          <button
            type="button"
            :class="['format-option', { active: editTourneyFormat === 'single_player' }]"
            @click="selectEditFormat('single_player')"
          >
            <AppIcon name="user" :size="15" />
            <strong>Single Player</strong>
          </button>
          <button
            type="button"
            :class="['format-option', { active: editTourneyFormat === 'battle_royale' }]"
            @click="selectEditFormat('battle_royale')"
          >
            <AppIcon name="trophy" :size="15" />
            <strong>Battle Royale</strong>
          </button>
        </div>

        <template v-if="editTourneyFormat === 'battle_royale'">
          <label class="field-label">MODE PESERTA BATTLE ROYALE</label>
          <div class="submode-toggle">
            <button
              type="button"
              :class="{ active: editTourneyParticipantType === 'team' }"
              @click="editTourneyParticipantType = 'team'; editTourneyTeamSize = Math.max(2, editTourneyTeamSize)"
            >
              BR Squad (Tim)
            </button>
            <button
              type="button"
              :class="{ active: editTourneyParticipantType === 'solo' }"
              @click="editTourneyParticipantType = 'solo'; editTourneyTeamSize = 1"
            >
              BR Solo (Individu)
            </button>
          </div>
        </template>

        <div class="split-fields">
          <div>
            <label class="field-label">
              {{ editTourneyParticipantType === 'solo' ? 'KUOTA PEMAIN' : 'KUOTA TIM' }}
            </label>
            <input
              v-model.number="editTourneySlots"
              class="input"
              type="number"
              :min="Math.max(2, editRegisteredCount)"
              max="100"
              required
            />
          </div>
          <div v-if="editTourneyParticipantType === 'team'">
            <label class="field-label">UKURAN TIM</label>
            <input
              v-model.number="editTourneyTeamSize"
              class="input"
              type="number"
              min="2"
              max="20"
              required
            />
          </div>
        </div>
        <small v-if="editRegisteredCount > 0" class="poster-help" style="display: block; margin-top: 5px;">
          Saat ini sudah ada {{ editRegisteredCount }} peserta terdaftar (kuota minimal {{ Math.max(2, editRegisteredCount) }}).
        </small>

        <label class="field-label">STATUS TURNAMEN</label>
        <select v-model="editTourneyStatus" class="input" required>
          <option value="open">Pendaftaran Dibuka (Open)</option>
          <option value="ongoing">Berlangsung (Ongoing)</option>
          <option value="completed">Selesai (Completed)</option>
          <option value="closed">Diarsipkan (Closed)</option>
        </select>

        <label class="field-label" for="edit-tournament-description">KETERANGAN / DESKRIPSI (OPSIONAL)</label>
        <textarea
          id="edit-tournament-description"
          v-model="editTourneyDescription"
          class="input textarea-input"
          rows="3"
          maxlength="2000"
          placeholder="Tuliskan deskripsi, hadiah, jadwal, atau regulasi khusus turnamen ini..."
        />
        <small class="poster-help" style="display: block; text-align: right; margin-top: 4px;">
          {{ editTourneyDescription.length }} / 2000 karakter
        </small>

        <label class="field-label" for="edit-tournament-poster">POSTER TURNAMEN (OPSIONAL)</label>
        <div class="poster-picker">
          <input
            id="edit-tournament-poster"
            class="poster-file-input"
            type="file"
            accept="image/png,image/jpeg,image/webp"
            aria-describedby="edit-tournament-poster-help"
            :disabled="editPosterProcessing"
            @change="handleEditPosterFile"
          />
          <small class="poster-help" id="edit-tournament-poster-help">PNG, JPG, atau WEBP; maksimal 1,5 MB setelah diproses.</small>
          <img v-if="editTourneyPosterPreview" :src="editTourneyPosterPreview" alt="Pratinjau poster turnamen" />
          <label
            v-else
            for="edit-tournament-poster"
            class="poster-picker-empty"
            :class="{ disabled: editPosterProcessing }"
          >
            <AppIcon name="plus" :size="20" />
            <span>{{ editPosterProcessing ? 'Memproses gambar...' : 'Klik untuk unggah poster' }}</span>
          </label>
          <div class="poster-picker-actions">
            <label
              for="edit-tournament-poster"
              class="btn ghost poster-file-btn"
              :class="{ disabled: editPosterProcessing }"
            >
              <AppIcon name="plus" :size="15" />
              {{ editPosterProcessing ? 'Memproses...' : editTourneyPosterPreview ? 'Ganti Gambar' : 'Pilih Gambar' }}
            </label>
            <button
              v-if="editTourneyPosterPreview || editPosterError"
              type="button"
              class="danger-icon"
              title="Hapus poster"
              aria-label="Hapus poster"
              @click="clearEditPoster"
            >
              <AppIcon name="trash" :size="16" />
            </button>
          </div>
          <small v-if="editPosterError" class="poster-error">{{ editPosterError }}</small>
        </div>
        <button
          class="btn primary full"
          type="submit"
          :disabled="loading || editPosterProcessing"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Simpan Perubahan' }} <AppIcon name="check" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL CREATE MATCH (FORMAT-AWARE) -->
    <ModalDialog
      v-if="modal === 'match' && managedTournament"
      :title="managedTournament.match_format === 'battle_royale' ? 'Buat Lobby Battle Royale' : 'Buat Pertandingan Baru'"
      @close="modal = null"
    >
      <p class="modal-copy">
        Turnamen: <strong>{{ managedTournament.name }}</strong> ({{ formatTournamentMode(managedTournament) }})
      </p>
      <form @submit.prevent="handleCreateMatchV2">
        <template v-if="managedTournament.match_format !== 'battle_royale'">
          <label class="field-label">
            {{ managedTournament.participant_type === 'solo' ? 'PEMAIN 1 (TERDAFTAR)' : 'TIM 1 (TERDAFTAR)' }}
          </label>
          <select v-model="matchParticipantA" class="input" required :disabled="managedParticipants.length < 2">
            <option value="">-- Pilih {{ participantUnit(managedTournament) }} 1 --</option>
            <option v-for="p in managedParticipants" :key="p.team_id" :value="p.team_name">
              {{ p.team_name }}
            </option>
          </select>

          <label class="field-label">
            {{ managedTournament.participant_type === 'solo' ? 'PEMAIN 2 (TERDAFTAR)' : 'TIM 2 (TERDAFTAR)' }}
          </label>
          <select v-model="matchParticipantB" class="input" required :disabled="managedParticipants.length < 2">
            <option value="">-- Pilih {{ participantUnit(managedTournament) }} 2 --</option>
            <option v-for="p in managedParticipants" :key="p.team_id" :value="p.team_name">
              {{ p.team_name }}
            </option>
          </select>

          <small v-if="managedParticipants.length < 2" class="poster-error" style="display: block; margin-top: 6px;">
            Minimal 2 {{ participantUnit(managedTournament).toLowerCase() }} harus terdaftar di turnamen ini terlebih dahulu.
          </small>

          <div class="split-fields">
            <div>
              <label class="field-label">NOMOR RONDE</label>
              <input v-model.number="matchRound" class="input" type="number" min="1" max="20" required />
            </div>
            <div>
              <label class="field-label">FORMAT SERI</label>
              <select v-model.number="matchBestOf" class="input">
                <option :value="1">Best of 1 (BO1)</option>
                <option :value="3">Best of 3 (BO3)</option>
                <option :value="5">Best of 5 (BO5)</option>
                <option :value="7">Best of 7 (BO7)</option>
              </select>
            </div>
          </div>
        </template>

        <template v-else>
          <label class="field-label">NAMA LOBBY / MAP</label>
          <input
            v-model="matchLobbyName"
            class="input"
            placeholder="Contoh: Match 1 — Erangel / Bermuda"
          />
          <label class="field-label">RONDE / HARI KE-</label>
          <input v-model.number="matchRound" class="input" type="number" min="1" max="20" required />
          <small class="poster-help" style="display: block; margin-top: 6px;">
            Seluruh {{ managedParticipants.length }} {{ participantUnit(managedTournament).toLowerCase() }} terdaftar otomatis dimasukkan ke dalam lobby ini.
          </small>
        </template>

        <label class="field-label">JADWAL PERTANDINGAN (OPSIONAL)</label>
        <input
          v-model="matchScheduleTime"
          class="input"
          type="datetime-local"
        />

        <button
          class="btn primary full"
          type="submit"
          :disabled="loading || (managedTournament.match_format !== 'battle_royale' && managedParticipants.length < 2)"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Simpan Pertandingan' }} <AppIcon name="calendar" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL AUTO-GENERATE BRACKET / LOBBY -->
    <ModalDialog
      v-if="modal === 'generate' && managedTournament"
      :title="managedTournament.match_format === 'battle_royale' ? 'Buat Lobby Battle Royale Otomatis' : 'Auto-Generate Bracket'"
      @close="modal = null"
    >
      <p class="modal-copy" v-if="managedTournament.match_format === 'battle_royale'">
        Membuat 1 lobby baru yang otomatis memuat seluruh <strong>{{ managedParticipants.length }} {{ participantUnit(managedTournament).toLowerCase() }}</strong> terdaftar pada turnamen <strong>{{ managedTournament.name }}</strong>.
      </p>
      <p class="modal-copy" v-else>
        <strong>Ronde 1</strong> otomatis memasangkan peserta yang terdaftar di turnamen. <strong>Ronde 2+</strong> otomatis memasangkan para pemenang dari ronde sebelumnya.
      </p>
      <form @submit.prevent="handleGenerateBracket">
        <div class="split-fields">
          <div>
            <label class="field-label">NOMOR RONDE</label>
            <input v-model.number="genRound" class="input" type="number" min="1" max="20" required />
          </div>
          <div v-if="managedTournament.match_format !== 'battle_royale'">
            <label class="field-label">FORMAT SERI</label>
            <select v-model.number="genBestOf" class="input">
              <option :value="1">BO1</option>
              <option :value="3">BO3</option>
              <option :value="5">BO5</option>
              <option :value="7">BO7</option>
            </select>
          </div>
        </div>
        <button
          class="btn primary full"
          type="submit"
          :disabled="loading || managedParticipants.length < 2"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Memproses...' : (managedTournament.match_format === 'battle_royale' ? 'Buat Lobby Sekarang' : 'Generate Bracket Sekarang') }}
          <AppIcon name="bolt" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL UPDATE SCHEDULE -->
    <ModalDialog v-if="modal === 'schedule' && activeMatch" :title="`Atur Jadwal Match #${activeMatch.id}`" @close="modal = null">
      <p class="modal-copy">
        {{ activeMatch.match_format === 'battle_royale'
          ? (activeMatch.lobby_name || `Match Lobby #${activeMatch.id}`)
          : `${activeMatch.team1_name || 'TBD'} vs ${activeMatch.team2_name || 'TBD'}` }}
      </p>
      <form @submit.prevent="handleUpdateSchedule">
        <label class="field-label">TANGGAL &amp; JAM MAIN</label>
        <input
          v-model="scheduleInput"
          class="input"
          type="datetime-local"
          required
        />
        <button class="btn primary full" type="submit" :disabled="loading" style="margin-top: 16px;">
          {{ loading ? 'Menyimpan...' : 'Simpan Jadwal' }} <AppIcon name="check" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL H2H SCORE & WINNER -->
    <ModalDialog v-if="modal === 'h2h-result' && activeMatch" :title="`Hasil Match #${activeMatch.id} (BO${activeMatch.best_of || 1})`" @close="modal = null">
      <form @submit.prevent="handleSaveH2hResult">
        <div class="h2h-score-grid">
          <div class="h2h-score-box">
            <label class="field-label">{{ activeMatch.team1_name || 'Peserta 1' }}</label>
            <input
              v-model.number="h2hScoreA"
              class="input"
              type="number"
              min="0"
              max="99"
              required
              @input="syncSuggestedWinner"
            />
          </div>
          <span class="h2h-score-colon">:</span>
          <div class="h2h-score-box">
            <label class="field-label">{{ activeMatch.team2_name || 'Peserta 2' }}</label>
            <input
              v-model.number="h2hScoreB"
              class="input"
              type="number"
              min="0"
              max="99"
              required
              @input="syncSuggestedWinner"
            />
          </div>
        </div>

        <label class="field-label">PILIH PEMENANG MATCH</label>
        <div class="winner-pick-grid">
          <button
            v-if="activeMatch.team1_name"
            type="button"
            :class="['winner-pick-btn', { active: h2hWinner === activeMatch.team1_name }]"
            @click="h2hWinner = activeMatch.team1_name"
          >
            <AppIcon name="crown" :size="15" />
            <span>{{ activeMatch.team1_name }}</span>
          </button>
          <button
            v-if="activeMatch.team2_name"
            type="button"
            :class="['winner-pick-btn', { active: h2hWinner === activeMatch.team2_name }]"
            @click="h2hWinner = activeMatch.team2_name"
          >
            <AppIcon name="crown" :size="15" />
            <span>{{ activeMatch.team2_name }}</span>
          </button>
        </div>

        <button
          class="btn primary full"
          type="submit"
          :disabled="loading || !h2hWinner"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Simpan Skor & Pemenang' }} <AppIcon name="check" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL BATTLE ROYALE LOBBY RESULTS -->
    <ModalDialog
      v-if="modal === 'br-result' && activeMatch"
      :title="`Input Poin Lobby — ${activeMatch.lobby_name || `Match #${activeMatch.id}`}`"
      wide
      @close="modal = null"
    >
      <p class="modal-copy">
        Aturan Poin Otomatis: <strong>1 poin / kill</strong> + Poin Placement (<code>#1: 10</code>, <code>#2: 6</code>, <code>#3: 5</code>, <code>#4: 4</code>, <code>#5: 3</code>, <code>#6: 2</code>, <code>#7-8: 1</code>).
      </p>
      <form @submit.prevent="handleSaveBrResults">
        <div v-if="brInputs.length > 0" class="br-input-table-wrap">
          <table class="br-input-table">
            <thead>
              <tr>
                <th>PESERTA</th>
                <th style="width: 110px;">RANK (#)</th>
                <th style="width: 110px;">KILLS</th>
                <th style="width: 90px;">PLACE PTS</th>
                <th style="width: 90px;">KILL PTS</th>
                <th style="width: 95px;">TOTAL</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="item in brInputs" :key="item.participant_id">
                <td><strong>{{ item.name }}</strong></td>
                <td>
                  <input
                    v-model.number="item.placement"
                    class="input compact-input"
                    type="number"
                    min="1"
                    max="100"
                    placeholder="#"
                  />
                </td>
                <td>
                  <input
                    v-model.number="item.kills"
                    class="input compact-input"
                    type="number"
                    min="0"
                    max="99"
                  />
                </td>
                <td>{{ previewPlacementPts(item.placement) }}</td>
                <td>{{ Math.max(0, Number(item.kills) || 0) }}</td>
                <td class="pts-col">
                  <strong>{{ previewPlacementPts(item.placement) + Math.max(0, Number(item.kills) || 0) }}</strong>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <div v-else class="empty-state" style="min-height: 120px;">
          <p>Belum ada peserta terdaftar di turnamen ini.</p>
        </div>

        <button
          class="btn primary full"
          type="submit"
          :disabled="loading || brInputs.length === 0"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Simpan Hasil Lobby & Update Klasemen' }} <AppIcon name="check" />
        </button>
      </form>
    </ModalDialog>
  </div>
</template>

<script setup lang="ts">
import { ref, computed, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import {
  api,
  getStoredAuth,
  formatTournamentMode,
  participantUnit,
  ApiTournament,
  ApiTeamSummary,
  ApiTournamentTeam,
  ApiMatch,
  ApiLeaderboardEntry,
  MatchFormat,
  ParticipantType,
} from '../api'
import AppIcon, { IconName } from '../components/AppIcon.vue'
import SectionTitle from '../components/SectionTitle.vue'
import StatusBadge from '../components/StatusBadge.vue'
import ModalDialog from '../components/ModalDialog.vue'

interface TimelineMatch extends ApiMatch {
  tournamentId: number
  tournamentName: string
}

const emit = defineEmits<{
  (e: 'toast', msg: string): void
}>()

const router = useRouter()
const tournaments = ref<ApiTournament[]>([])
const teams = ref<ApiTeamSummary[]>([])
const teamSearch = ref('')

const openMenuId = ref<number | null>(null)
const managedTournamentId = ref<number | null>(null)
const managerTab = ref<'matches' | 'leaderboard' | 'participants'>('matches')
const managerLoading = ref(false)
const managedParticipants = ref<ApiTournamentTeam[]>([])
const managedMatches = ref<ApiMatch[]>([])
const managedLeaderboard = ref<ApiLeaderboardEntry[]>([])
const allAdminMatches = ref<TimelineMatch[]>([])

const modal = ref<
  'tournament' | 'edit-tournament' | 'match' | 'generate' | 'schedule' | 'h2h-result' | 'br-result' | 'all-teams' | null
>(null)

const STATUS_OPTIONS = [
  { value: 'open', label: 'Pendaftaran Dibuka', dotClass: 'open' },
  { value: 'ongoing', label: 'Berlangsung', dotClass: 'ongoing' },
  { value: 'completed', label: 'Selesai', dotClass: 'completed' },
  { value: 'closed', label: 'Diarsipkan', dotClass: 'closed' },
]

// Create tournament form
const newTourneyName = ref('')
const newTourneySlots = ref(16)
const newTourneyFormat = ref<MatchFormat>('squad_vs_squad')
const newTourneyParticipantType = ref<ParticipantType>('team')
const newTourneyTeamSize = ref(5)
const newTourneyDescription = ref('')
const newTourneyPoster = ref<string | null>(null)
const posterError = ref('')
const posterProcessing = ref(false)
let posterRequest = 0

// Edit tournament form
const editingTourneyId = ref<number | null>(null)
const editTourneyName = ref('')
const editTourneySlots = ref(16)
const editRegisteredCount = ref(0)
const editTourneyStatus = ref('open')
const editTourneyFormat = ref<MatchFormat>('squad_vs_squad')
const editTourneyParticipantType = ref<ParticipantType>('team')
const editTourneyTeamSize = ref(5)
const editTourneyDescription = ref('')
const editTourneyPosterPreview = ref<string | null>(null)
const editTourneyPosterNew = ref<string | null>(null)
const editClearPoster = ref(false)
const editPosterError = ref('')
const editPosterProcessing = ref(false)
let editPosterRequest = 0

// Match creation & generate
const matchParticipantA = ref('')
const matchParticipantB = ref('')
const matchRound = ref(1)
const matchBestOf = ref(1)
const matchLobbyName = ref('')
const matchScheduleTime = ref('')
const genRound = ref(1)
const genBestOf = ref(1)

// Match editing (schedule / H2H result / BR result)
const activeMatch = ref<ApiMatch | null>(null)
const scheduleInput = ref('')
const h2hScoreA = ref(0)
const h2hScoreB = ref(0)
const h2hWinner = ref('')
const brInputs = ref<Array<{ participant_id: number; name: string; placement: number | null; kills: number }>>([])

const loading = ref(false)
const auth = ref(getStoredAuth())
const apiOnline = ref<boolean | null>(null)
const apiHost = typeof window !== 'undefined' && window.location.host ? window.location.host : 'same-origin'

const managedTournament = computed(
  () => tournaments.value.find((t) => t.id === managedTournamentId.value) || null
)

const filteredTeams = computed(() => {
  const q = teamSearch.value.trim().toLowerCase()
  if (!q) return teams.value
  return teams.value.filter(
    (t) =>
      t.name.toLowerCase().includes(q) ||
      (t.captain_username || '').toLowerCase().includes(q)
  )
})

const timelineMatches = computed(() => {
  const sorted = [...allAdminMatches.value].sort((a, b) => {
    const aDone = a.status === 'completed' ? 1 : 0
    const bDone = b.status === 'completed' ? 1 : 0
    if (aDone !== bDone) return aDone - bDone
    if (a.schedule_time && b.schedule_time) return a.schedule_time.localeCompare(b.schedule_time)
    if (a.schedule_time) return -1
    if (b.schedule_time) return 1
    return a.id - b.id
  })
  return sorted.slice(0, 6)
})

const monogramOf = (name: string) => {
  const words = name.trim().split(/\s+/).filter(Boolean)
  if (words.length >= 2) return (words[0][0] + words[1][0]).toUpperCase()
  return (name.trim().slice(0, 2) || '?').toUpperCase()
}

const statusTone = (status: string | null | undefined): 'green' | 'purple' | 'orange' | 'blue' | 'gray' => {
  switch ((status || 'open').toLowerCase()) {
    case 'open':
      return 'green'
    case 'ongoing':
      return 'orange'
    case 'completed':
      return 'blue'
    case 'closed':
      return 'gray'
    default:
      return 'purple'
  }
}

const statusLabel = (status: string | null | undefined) => {
  switch ((status || 'open').toLowerCase()) {
    case 'open':
      return 'OPEN'
    case 'ongoing':
      return 'LIVE'
    case 'completed':
      return 'SELESAI'
    case 'closed':
      return 'ARSIP'
    default:
      return (status || 'OPEN').toUpperCase()
  }
}

const BR_PLACEMENT_TABLE = [10, 6, 5, 4, 3, 2, 1, 1]
const previewPlacementPts = (placement: number | null) => {
  const p = Number(placement)
  if (!Number.isFinite(p) || p < 1 || p > BR_PLACEMENT_TABLE.length) return 0
  return BR_PLACEMENT_TABLE[p - 1]
}

const formatScheduleDisplay = (raw: string) => {
  const clean = raw.replace('T', ' ').slice(0, 16)
  return `${clean} WIB`
}

const stats = computed<{ label: string; value: string; meta: string; icon: IconName }[]>(() => [
  { label: 'Turnamen Anda', value: String(tournaments.value.length), meta: 'Dibuat oleh akun ini', icon: 'trophy' },
  { label: 'Total Pertandingan', value: String(allAdminMatches.value.length), meta: 'Di seluruh turnamen Anda', icon: 'swords' },
  { label: 'Akses Admin', value: auth.value.role === 'admin' ? 'AKTIF' : 'NON-ADMIN', meta: auth.value.username || 'Anonymous', icon: 'shield' },
  { label: 'Status Server', value: apiOnline.value === false ? 'OFFLINE' : 'ONLINE', meta: apiHost, icon: 'bolt' },
])

const loadAllAdminMatches = async (list: ApiTournament[]) => {
  if (list.length === 0) {
    allAdminMatches.value = []
    return
  }
  const results = await Promise.all(
    list.map(async (t) => {
      const r = await api.getTournamentMatchesById(t.id)
      const items = r.ok && r.data ? r.data : []
      return items.map((m) => ({
        ...m,
        tournamentId: t.id,
        tournamentName: t.name,
      }))
    })
  )
  allAdminMatches.value = results.flat()
}

const loadManagedTournamentData = async (tournamentId: number) => {
  managerLoading.value = true
  const [pRes, mRes, lRes] = await Promise.all([
    api.getTournamentTeamsById(tournamentId),
    api.getTournamentMatchesById(tournamentId),
    api.getTournamentLeaderboardById(tournamentId),
  ])
  managerLoading.value = false
  managedParticipants.value = pRes.ok && pRes.data ? pRes.data : []
  managedMatches.value = mRes.ok && mRes.data ? mRes.data : []
  managedLeaderboard.value = lRes.ok && lRes.data ? lRes.data : []
  await loadAllAdminMatches(tournaments.value)
}

const selectManagedTournament = async (id: number, scroll = false) => {
  managedTournamentId.value = id
  await loadManagedTournamentData(id)
  if (scroll) {
    const el = document.getElementById('admin-match-manager')
    if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' })
  }
}

const toggleTournamentMenu = (id: number) => {
  openMenuId.value = openMenuId.value === id ? null : id
}

const openTournamentParticipants = async (id: number) => {
  openMenuId.value = null
  managerTab.value = 'participants'
  await selectManagedTournament(id, true)
}

const openTournamentMatches = async (id: number) => {
  openMenuId.value = null
  managerTab.value = 'matches'
  await selectManagedTournament(id, true)
}

const handleQuickStatusChange = async (t: ApiTournament, newStatus: string) => {
  openMenuId.value = null
  if ((t.status || 'open') === newStatus) return
  loading.value = true
  const res = await api.updateTournament(t.id, {
    name: t.name,
    max_teams: t.total_slots,
    status: newStatus,
    match_format: t.match_format,
    participant_type: t.participant_type,
    team_size: t.team_size,
  })
  loading.value = false
  if (res.ok) {
    emit('toast', `Status "${t.name}" diubah menjadi ${statusLabel(newStatus)}.`)
    await loadData()
  } else {
    emit('toast', res.message || 'Gagal mengubah status turnamen')
  }
}

const handleDuplicateTournament = async (t: ApiTournament) => {
  openMenuId.value = null
  if (loading.value) return
  const base = t.name.slice(0, 88)
  const suffix = ` (Copy ${Math.floor(10 + Math.random() * 89)})`
  const copyName = `${base}${suffix}`
  loading.value = true
  const res = await api.createTournament(copyName, t.total_slots, t.poster_image || null, {
    match_format: t.match_format,
    participant_type: t.participant_type,
    team_size: t.team_size,
    description: t.description || null,
  })
  loading.value = false
  if (res.ok) {
    emit('toast', `Turnamen diduplikat sebagai "${copyName}"!`)
    if (res.data?.id) managedTournamentId.value = res.data.id
    await loadData()
  } else {
    emit('toast', res.message || 'Gagal menduplikat turnamen')
  }
}

const loadData = async () => {
  const healthRes = await api.checkHealth()
  apiOnline.value = healthRes.ok
  if (auth.value.role === 'admin') {
    const tourneyRes = await api.getAdminTournaments()
    if (tourneyRes.ok && tourneyRes.data) {
      tournaments.value = tourneyRes.data
      if (tourneyRes.data.length > 0) {
        const exists = tourneyRes.data.some((t) => t.id === managedTournamentId.value)
        if (!exists) {
          managedTournamentId.value = tourneyRes.data[0].id
        }
        if (managedTournamentId.value !== null) {
          await loadManagedTournamentData(managedTournamentId.value)
        }
      } else {
        managedTournamentId.value = null
        managedParticipants.value = []
        managedMatches.value = []
        managedLeaderboard.value = []
        allAdminMatches.value = []
      }
    } else if (!tourneyRes.ok && tourneyRes.message) {
      emit('toast', tourneyRes.message)
    }
  }
  const teamsRes = await api.getTeams()
  if (teamsRes.ok && teamsRes.data) teams.value = teamsRes.data
}

onMounted(() => {
  auth.value = getStoredAuth()
  loadData()
})

const selectNewFormat = (fmt: MatchFormat) => {
  newTourneyFormat.value = fmt
  if (fmt === 'squad_vs_squad') {
    newTourneyParticipantType.value = 'team'
    newTourneyTeamSize.value = 5
  } else if (fmt === 'single_player') {
    newTourneyParticipantType.value = 'solo'
    newTourneyTeamSize.value = 1
  } else {
    newTourneyParticipantType.value = 'team'
    newTourneyTeamSize.value = 4
  }
}

const selectEditFormat = (fmt: MatchFormat) => {
  editTourneyFormat.value = fmt
  if (fmt === 'squad_vs_squad') {
    editTourneyParticipantType.value = 'team'
    editTourneyTeamSize.value = Math.max(2, editTourneyTeamSize.value || 5)
  } else if (fmt === 'single_player') {
    editTourneyParticipantType.value = 'solo'
    editTourneyTeamSize.value = 1
  } else if (editTourneyParticipantType.value === 'team') {
    editTourneyTeamSize.value = Math.max(2, editTourneyTeamSize.value || 4)
  }
}

const openCreateTournamentModal = () => {
  openMenuId.value = null
  newTourneyName.value = ''
  newTourneySlots.value = 16
  newTourneyDescription.value = ''
  selectNewFormat('squad_vs_squad')
  clearPoster()
  modal.value = 'tournament'
}

const compressPoster = (file: File, maxDimension = 1600, quality = 0.82) =>
  new Promise<string>((resolve, reject) => {
    const img = new Image()
    const url = URL.createObjectURL(file)
    img.onload = () => {
      const scale = Math.min(1, maxDimension / img.width, maxDimension / img.height)
      const canvas = document.createElement('canvas')
      canvas.width = Math.max(1, Math.round(img.width * scale))
      canvas.height = Math.max(1, Math.round(img.height * scale))
      const ctx = canvas.getContext('2d')
      URL.revokeObjectURL(url)
      if (!ctx) {
        reject(new Error('Canvas tidak didukung browser ini'))
        return
      }
      ctx.drawImage(img, 0, 0, canvas.width, canvas.height)
      const poster = canvas.toDataURL('image/jpeg', quality)
      if (poster.length > 1_500_000) {
        reject(new Error('Poster terlalu besar setelah diproses.'))
        return
      }
      resolve(poster)
    }
    img.onerror = () => {
      URL.revokeObjectURL(url)
      reject(new Error('Gagal membaca gambar'))
    }
    img.src = url
  })

const handlePosterFile = async (event: Event) => {
  const input = event.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  posterError.value = ''
  if (!file) return
  if (!['image/png', 'image/jpeg', 'image/webp'].includes(file.type)) {
    posterError.value = 'Format poster harus PNG, JPG, atau WEBP.'
    return
  }
  if (file.size > 8 * 1024 * 1024) {
    posterError.value = 'Ukuran gambar maksimal 8 MB.'
    return
  }
  const request = ++posterRequest
  posterProcessing.value = true
  try {
    const poster = await compressPoster(file)
    if (request === posterRequest && modal.value === 'tournament') newTourneyPoster.value = poster
  } catch (error: any) {
    if (request === posterRequest && modal.value === 'tournament') {
      posterError.value = error?.message || 'Gagal memproses gambar.'
    }
  } finally {
    if (request === posterRequest) posterProcessing.value = false
  }
}

const clearPoster = () => {
  posterRequest++
  posterProcessing.value = false
  newTourneyPoster.value = null
  posterError.value = ''
}

const closeTournamentModal = () => {
  modal.value = null
  clearPoster()
}

const openEditTournamentModal = (t: ApiTournament) => {
  editPosterRequest++
  editPosterProcessing.value = false
  editPosterError.value = ''
  editingTourneyId.value = t.id
  editTourneyName.value = t.name
  editTourneySlots.value = t.total_slots
  editRegisteredCount.value = Math.max(0, t.total_slots - t.available_slots)
  editTourneyStatus.value = (t.status || 'open').toLowerCase()
  editTourneyFormat.value = t.match_format || 'squad_vs_squad'
  editTourneyParticipantType.value = t.participant_type || 'team'
  editTourneyTeamSize.value = t.team_size || 5
  editTourneyDescription.value = t.description || ''
  editTourneyPosterPreview.value = t.poster_image || null
  editTourneyPosterNew.value = null
  editClearPoster.value = false
  modal.value = 'edit-tournament'
}

const handleEditPosterFile = async (event: Event) => {
  const input = event.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  editPosterError.value = ''
  if (!file) return
  if (!['image/png', 'image/jpeg', 'image/webp'].includes(file.type)) {
    editPosterError.value = 'Format poster harus PNG, JPG, atau WEBP.'
    return
  }
  if (file.size > 8 * 1024 * 1024) {
    editPosterError.value = 'Ukuran gambar maksimal 8 MB.'
    return
  }
  const request = ++editPosterRequest
  editPosterProcessing.value = true
  try {
    const poster = await compressPoster(file)
    if (request === editPosterRequest && modal.value === 'edit-tournament') {
      editTourneyPosterPreview.value = poster
      editTourneyPosterNew.value = poster
      editClearPoster.value = false
    }
  } catch (error: any) {
    if (request === editPosterRequest && modal.value === 'edit-tournament') {
      editPosterError.value = error?.message || 'Gagal memproses gambar.'
    }
  } finally {
    if (request === editPosterRequest) editPosterProcessing.value = false
  }
}

const clearEditPoster = () => {
  editPosterRequest++
  editPosterProcessing.value = false
  editTourneyPosterPreview.value = null
  editTourneyPosterNew.value = null
  editClearPoster.value = true
  editPosterError.value = ''
}

const closeEditTournamentModal = () => {
  editPosterRequest++
  editPosterProcessing.value = false
  editPosterError.value = ''
  editingTourneyId.value = null
  modal.value = null
}

const handleCreateTournament = async () => {
  if (loading.value || posterProcessing.value) return
  if (posterError.value) {
    emit('toast', posterError.value)
    return
  }
  loading.value = true
  const res = await api.createTournament(
    newTourneyName.value,
    newTourneySlots.value,
    newTourneyPoster.value,
    {
      match_format: newTourneyFormat.value,
      participant_type: newTourneyParticipantType.value,
      team_size: newTourneyTeamSize.value,
      description: newTourneyDescription.value.trim() || null,
    }
  )
  loading.value = false
  if (res.ok) {
    emit('toast', `Turnamen "${newTourneyName.value}" berhasil dibuat!`)
    if (res.data?.id) managedTournamentId.value = res.data.id
    modal.value = null
    newTourneyName.value = ''
    newTourneyDescription.value = ''
    clearPoster()
    await loadData()
  } else {
    emit('toast', res.message || "Gagal membuat turnamen (Pastikan Anda login sebagai role 'admin')")
  }
}

const handleUpdateTournament = async () => {
  if (loading.value || editPosterProcessing.value || editingTourneyId.value === null) return
  if (editPosterError.value) {
    emit('toast', editPosterError.value)
    return
  }
  if (editTourneySlots.value < editRegisteredCount.value) {
    emit('toast', `Kuota tidak boleh kurang dari jumlah peserta terdaftar (${editRegisteredCount.value})`)
    return
  }
  loading.value = true
  const res = await api.updateTournament(editingTourneyId.value, {
    name: editTourneyName.value.trim(),
    max_teams: editTourneySlots.value,
    status: editTourneyStatus.value,
    poster_image: editTourneyPosterNew.value,
    clear_poster: editClearPoster.value,
    match_format: editTourneyFormat.value,
    participant_type: editTourneyParticipantType.value,
    team_size: editTourneyTeamSize.value,
    description: editTourneyDescription.value.trim(),
  })
  loading.value = false
  if (res.ok) {
    emit('toast', `Turnamen "${editTourneyName.value.trim()}" berhasil diperbarui!`)
    closeEditTournamentModal()
    await loadData()
  } else {
    emit('toast', res.message || 'Gagal memperbarui turnamen')
  }
}

const handleDeleteTournament = async (name: string) => {
  openMenuId.value = null
  if (!confirm(`Hapus turnamen "${name}"?`)) return
  const res = await api.deleteTournament(name)
  if (res.ok) {
    emit('toast', `Turnamen "${name}" berhasil dihapus.`)
    await loadData()
  } else {
    emit('toast', res.message || 'Gagal menghapus turnamen (hanya admin pembuat)')
  }
}

const openCreateMatchModal = () => {
  openMenuId.value = null
  matchParticipantA.value = ''
  matchParticipantB.value = ''
  const maxRound = managedMatches.value.reduce((acc, m) => Math.max(acc, m.round_number || 1), 1)
  matchRound.value = managedMatches.value.length > 0 ? maxRound : 1
  matchBestOf.value = 1
  matchLobbyName.value = ''
  matchScheduleTime.value = ''
  modal.value = 'match'
}

const openGenerateModal = () => {
  openMenuId.value = null
  const maxRound = managedMatches.value.reduce((acc, m) => Math.max(acc, m.round_number || 0), 0)
  genRound.value = managedTournament.value?.match_format === 'battle_royale'
    ? Math.max(1, maxRound || 1)
    : maxRound + 1
  genBestOf.value = 1
  modal.value = 'generate'
}

const handleCreateMatchV2 = async () => {
  if (!managedTournament.value) return
  if (
    managedTournament.value.match_format !== 'battle_royale' &&
    matchParticipantA.value === matchParticipantB.value
  ) {
    emit('toast', 'Peserta 1 dan Peserta 2 tidak boleh sama!')
    return
  }
  loading.value = true
  const res = await api.createMatchV2(managedTournament.value.id, {
    participant_a_name:
      managedTournament.value.match_format === 'battle_royale' ? null : matchParticipantA.value,
    participant_b_name:
      managedTournament.value.match_format === 'battle_royale' ? null : matchParticipantB.value,
    round_number: matchRound.value,
    best_of: matchBestOf.value,
    schedule_time: matchScheduleTime.value || null,
    lobby_name: matchLobbyName.value.trim() || null,
  })
  loading.value = false
  if (res.ok) {
    emit('toast', res.message || 'Pertandingan berhasil ditambahkan!')
    modal.value = null
    managerTab.value = 'matches'
    await loadManagedTournamentData(managedTournament.value.id)
  } else {
    emit('toast', res.message || 'Gagal membuat pertandingan')
  }
}

const handleGenerateBracket = async () => {
  if (!managedTournament.value) return
  loading.value = true
  const res = await api.generateBracket(managedTournament.value.id, {
    round_number: genRound.value,
    best_of: genBestOf.value,
  })
  loading.value = false
  if (res.ok) {
    emit('toast', res.message || 'Bracket berhasil digenerate!')
    modal.value = null
    managerTab.value = 'matches'
    await loadManagedTournamentData(managedTournament.value.id)
  } else {
    emit('toast', res.message || 'Gagal meng-generate bracket')
  }
}

const openScheduleModal = (m: ApiMatch) => {
  activeMatch.value = m
  scheduleInput.value = m.schedule_time ? m.schedule_time.replace(' ', 'T').slice(0, 16) : ''
  modal.value = 'schedule'
}

const openScheduleFromTimeline = async (m: TimelineMatch) => {
  if (managedTournamentId.value !== m.tournamentId) {
    await selectManagedTournament(m.tournamentId, false)
  }
  openScheduleModal(m)
}

const openMatchResultFromTimeline = async (m: TimelineMatch) => {
  if (managedTournamentId.value !== m.tournamentId) {
    await selectManagedTournament(m.tournamentId, false)
  }
  if (m.match_format === 'battle_royale') {
    openBrResultModal(m)
  } else {
    openH2hResultModal(m)
  }
}

const handleUpdateSchedule = async () => {
  if (!activeMatch.value || !managedTournament.value || !scheduleInput.value) return
  loading.value = true
  const res = await api.updateMatchScheduleById(activeMatch.value.id, scheduleInput.value)
  loading.value = false
  if (res.ok) {
    emit('toast', 'Jadwal pertandingan berhasil diperbarui!')
    modal.value = null
    await loadManagedTournamentData(managedTournament.value.id)
  } else {
    emit('toast', res.message || 'Gagal memperbarui jadwal')
  }
}

const openH2hResultModal = (m: ApiMatch) => {
  activeMatch.value = m
  h2hScoreA.value = m.score_a ?? 0
  h2hScoreB.value = m.score_b ?? 0
  h2hWinner.value = m.winner_name || ''
  modal.value = 'h2h-result'
}

const syncSuggestedWinner = () => {
  if (!activeMatch.value) return
  if (h2hScoreA.value > h2hScoreB.value && activeMatch.value.team1_name) {
    h2hWinner.value = activeMatch.value.team1_name
  } else if (h2hScoreB.value > h2hScoreA.value && activeMatch.value.team2_name) {
    h2hWinner.value = activeMatch.value.team2_name
  }
}

const handleSaveH2hResult = async () => {
  if (!activeMatch.value || !managedTournament.value || !h2hWinner.value) return
  loading.value = true
  const res = await api.setH2hMatchResult(activeMatch.value.id, {
    winner_name: h2hWinner.value,
    score_a: Number(h2hScoreA.value) || 0,
    score_b: Number(h2hScoreB.value) || 0,
  })
  loading.value = false
  if (res.ok) {
    emit('toast', `Hasil Match #${activeMatch.value.id} disimpan! Pemenang: ${h2hWinner.value}`)
    modal.value = null
    await loadManagedTournamentData(managedTournament.value.id)
  } else {
    emit('toast', res.message || 'Gagal menyimpan hasil pertandingan')
  }
}

const openBrResultModal = (m: ApiMatch) => {
  activeMatch.value = m
  const existingMap = new Map(m.lobby_results.map((r) => [r.participant_id, r]))
  if (managedParticipants.value.length > 0) {
    brInputs.value = managedParticipants.value.map((p) => {
      const prev = existingMap.get(p.team_id)
      return {
        participant_id: p.team_id,
        name: p.team_name,
        placement: prev?.placement ?? null,
        kills: prev?.kills ?? 0,
      }
    })
  } else {
    brInputs.value = m.lobby_results.map((r) => ({
      participant_id: r.participant_id,
      name: r.name,
      placement: r.placement,
      kills: r.kills,
    }))
  }
  modal.value = 'br-result'
}

const handleSaveBrResults = async () => {
  if (!activeMatch.value || !managedTournament.value) return
  loading.value = true
  const payload = brInputs.value.map((item) => ({
    participant_id: item.participant_id,
    placement: item.placement ? Number(item.placement) : null,
    kills: Math.max(0, Number(item.kills) || 0),
  }))
  const res = await api.saveBrMatchResults(activeMatch.value.id, payload)
  loading.value = false
  if (res.ok) {
    emit('toast', 'Poin lobby Battle Royale & klasemen turnamen diperbarui!')
    modal.value = null
    await loadManagedTournamentData(managedTournament.value.id)
  } else {
    emit('toast', res.message || 'Gagal menyimpan hasil Battle Royale')
  }
}

const handleDeleteMatch = async (matchId: number) => {
  if (!managedTournament.value) return
  if (!confirm(`Hapus Match #${matchId}?`)) return
  const res = await api.deleteMatch(matchId)
  if (res.ok) {
    emit('toast', `Match #${matchId} dihapus.`)
    await loadManagedTournamentData(managedTournament.value.id)
  } else {
    emit('toast', res.message || 'Gagal menghapus pertandingan')
  }
}
</script>
