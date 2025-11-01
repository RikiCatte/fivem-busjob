const BusJobApp = {
    data() {
        return {
            isUIVisible: false,
            isRouteVisible: false,
            playerData: {
                level: 1,
                xp: 0,
                nextLevelXp: 1500
            },
            missions: [],
            activeMission: {
                name: "",
                currentStop: 0,
                totalStops: 0,
                nextStop: "",
                passengers: 0,
                maxPassengers: 0
            },
            passengerState: 100,
            vehiclePercent: 100,
            searchQuery: "",
            config: null,
            vehicleHealth: 1000,
            vehicleHealthStatus: 'perfect',
            vehicleHealthIcon: 'img/heart.png',
            vehicleHealthText: 'Veicolo perfetto',
            vehiclePenaltyText: '',
            timeLeft: null,
            timeMax: null
        };
    },
    computed: {
        timePercent() {
            if (!this.timeMax || this.timeMax === 0) return 0;
            return Math.max(0, Math.min(100, (this.timeLeft / this.timeMax) * 100));
        },
        timeColor() {
            if (this.timePercent > 50) return '#A1E91A';
            if (this.timePercent > 20) return '#F2D53B';
            return '#F25B3B';
        },
        filteredMissions() {
            const query = this.searchQuery.toLowerCase();
            return this.missions.filter(mission =>
                mission.name.toLowerCase().includes(query) ||
                mission.difficulty.toLowerCase().includes(query)
            );
        },
        stopPercentage() {
            if (!this.timeMax || this.timeMax === 0) return 0;
            return Math.max(0, Math.min(100, (this.timeLeft / this.timeMax) * 100));
        },
        passengerPercentage() {
            if (this.activeMission.maxPassengers === 0) return 0;
            return Math.min(100, (this.activeMission.passengers / this.activeMission.maxPassengers) * 100);
        }
        ,
        xpPercentage() {
            const next = this.playerData && this.playerData.nextLevelXp ? this.playerData.nextLevelXp : 0
            const xp = this.playerData && this.playerData.xp ? this.playerData.xp : 0
            if (!next || next <= 0) return 0
            return Math.max(0, Math.min(100, Math.floor((xp / next) * 100)))
        }
    },
    methods: {
        getLang(key, ...args) {
            if (!this.config || !this.config.Language) {
                return key;
            }

            const text = this.config.Language[key] || key;
            if (args.length > 0) {
                return text.replace(/%s/g, () => args.shift());
            }
            return text;
        },

        /**
         * restituisce lo stato del veicolo in base al valore di health
         * @param {number} value - valore di health del veicolo
         * (legge le soglie da this.config.VehicleHealthThresholds se presenti, altrimenti usa i default)
         */
        getVehicleStateFromHealth(value) {
            // valori default
            const defaults = {
                perfect: 900,
                good: 750,
                fair: 500,
                poor: 200
            };

            const thresholds = (this.config && this.config.VehicleHealthThresholds) ? this.config.VehicleHealthThresholds : defaults;

            const perfect = (typeof thresholds.perfect === 'number') ? thresholds.perfect : defaults.perfect;
            const good = (typeof thresholds.good === 'number') ? thresholds.good : defaults.good;
            const fair = (typeof thresholds.fair === 'number') ? thresholds.fair : defaults.fair;
            const poor = (typeof thresholds.poor === 'number') ? thresholds.poor : defaults.poor;

            if (value >= perfect) return 'perfect';
            if (value >= good) return 'good';
            if (value >= fair) return 'fair';
            if (value >= poor) return 'poor';
            return 'fail';
        },

        /**
         * Restituisce icon / healthText / penaltyText per uno stato, cercando prima in config.Language
         * e usando fallback hardcoded se non presenti.
         * @param {string} state - stato del veicolo 
         */
        getVehicleStateInfo(state) {
            const cfg = this.config || {};
            const lang = cfg.Language || {};

            const defaults = {
                perfect: {
                    icon: 'img/state-perfect.png',
                    healthText: 'Veicolo perfetto',
                    penaltyText: ''
                },
                good: {
                    icon: 'img/state-good.png',
                    healthText: 'Veicolo buono',
                    penaltyText: '-10% guadagno'
                },
                fair: {
                    icon: 'img/state-fair.png',
                    healthText: 'Veicolo danneggiato',
                    penaltyText: '-20% guadagno'
                },
                poor: {
                    icon: 'img/state-poor.png',
                    healthText: 'Veicolo molto danneggiato',
                    penaltyText: '-50% guadagno'
                },
                fail: {
                    icon: 'img/state-fail.png',
                    healthText: 'Veicolo distrutto',
                    penaltyText: 'Missione fallita'
                }
            };

            const keyBase = 'ui_state_' + state;

            return {
                icon: (lang[keyBase + '_icon'] || defaults[state].icon),
                healthText: (lang[keyBase + '_healthText'] || defaults[state].healthText),
                penaltyText: (lang[keyBase + '_penaltyText'] || defaults[state].penaltyText),
            };
        },
        // mappa una percentuale 0..100 a uno stato usato per icone/testi
        getStateFromPercent(percent) {
            const v = (typeof percent === 'number') ? percent : 100;
            if (v >= 80) return 'perfect';
            if (v >= 60) return 'good';
            if (v >= 40) return 'fair';
            if (v >= 20) return 'poor';
            return 'fail';
        },

        // restituisce icona + testo per uno stato basato su percentuale
        getStateInfoFromPercent(percent) {
            const state = this.getStateFromPercent(percent);
            return this.getVehicleStateInfo(state);
        },
        getPassengerStateInfo(value) {
            const cfg = this.config || {};
            const lang = cfg.Language || {};

            // range: >=80 perfetto, >=60 buono, >=40 discreto, >=20 scarso, <20 fallito
            const defaults = {
                perfect: { icon: 'img/state-perfect.png', text: 'Passeggeri Felici' },
                good: { icon: 'img/state-good.png', text: 'Passeggeri Soddisfatti' },
                fair: { icon: 'img/state-fair.png', text: 'Passeggeri Insoddisfatti' },
                poor: { icon: 'img/state-poor.png', text: 'Passeggeri Arrabbiati' },
                fail: { icon: 'img/state-fail.png', text: 'Missione Fallita' },
            };

            const v = (typeof value === 'number') ? value : 100;

            if (v >= 80) return {
                icon: (lang['ui_passenger_perfect_icon'] || lang['ui_state_perfect_icon'] || defaults.perfect.icon),
                text: (lang['ui_passenger_perfect_text'] || lang['ui_state_perfect_healthText'] || defaults.perfect.text)
            };
            if (v >= 60) return {
                icon: (lang['ui_passenger_good_icon'] || lang['ui_state_good_icon'] || defaults.good.icon),
                text: (lang['ui_passenger_good_text'] || lang['ui_state_good_healthText'] || defaults.good.text)
            };
            if (v >= 40) return {
                icon: (lang['ui_passenger_fair_icon'] || lang['ui_state_fair_icon'] || defaults.fair.icon),
                text: (lang['ui_passenger_fair_text'] || lang['ui_state_fair_healthText'] || defaults.fair.text)
            };
            if (v >= 20) return {
                icon: (lang['ui_passenger_poor_icon'] || lang['ui_state_poor_icon'] || defaults.poor.icon),
                text: (lang['ui_passenger_poor_text'] || lang['ui_state_poor_healthText'] || defaults.poor.text)
            };
            return {
                icon: (lang['ui_passenger_fail_icon'] || lang['ui_state_fail_icon'] || defaults.fail.icon),
                text: (lang['ui_passenger_fail_text'] || lang['ui_state_fail_healthText'] || defaults.fail.text)
            };
        },

        showUI() {
            this.isUIVisible = true;
            this.isRouteVisible = false;
        },
        showRouteUI() {
            this.isUIVisible = false;
            this.isRouteVisible = true;
        },
        hideUI() {
            this.isUIVisible = false;
            this.isRouteVisible = false;
            fetch('https://busjob/closeUI', {
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json'
                },
                body: JSON.stringify({})
            });
        },
        hideRouteUI() {
            this.isRouteVisible = false;
            this.hideUI();
        },
        playSound(fileName) {
            try {
                if (!fileName) return;
                
                if (typeof Howl === 'undefined') {
                    console.error('[busjob-ui] Howl is not loaded - include howler.min.js in ui.html');
                    return;
                }

                this._sounds = this._sounds || {}
                const srcPath = '../soundsEffects/' + fileName

                if (!this._sounds[srcPath]) {
                    this._sounds[srcPath] = new Howl({ src: [srcPath], volume: 1.0, loop: false })
                }

                try {
                    this._sounds[srcPath].stop()
                } catch (e) {}

                this._sounds[srcPath].play()
            } catch (err) {
                console.error('[busjob-ui] playSound error', err);
            }
        },

        acceptMission(mission) {
            if (mission.locked) return;

            fetch('https://busjob/acceptMission', {
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json'
                },
                body: JSON.stringify({
                    missionId: mission.id
                })
            });
            this.hideUI();
        },

        getDifficultyColor(difficulty) {
            switch (difficulty) {
                case 'easy': return '#3BF287';
                case 'medium': return '#F2D53B';
                case 'hard': return '#F25B3B';
                default: return '#D2DDE3';
            }
        },

        getDifficultyText(difficulty) {
            switch (difficulty) {
                case 'easy': return this.getLang("difficulty_easy");
                case 'medium': return this.getLang("difficulty_medium");
                case 'hard': return this.getLang("difficulty_hard");
                default: return this.getLang("difficulty_unknown");
            }
        },

        formatMoney(amount) {
            if (amount >= 1000000) {
                return '$' + (amount / 1000000).toFixed(1) + 'M';
            } else if (amount >= 1000) {
                return '$' + (amount / 1000).toFixed(1) + 'K';
            } else {
                return '$' + amount;
            }
        }
    },
    mounted() {
        window.addEventListener('message', (event) => {
            const data = event.data;

            if (data.type === 'updateTime') {
                this.timeLeft = data.timeLeft;
                this.timeMax = data.timeMax;
            }

            if (data.type === 'vehicleHealth') {
                this.vehicleHealth = data.value;

                // calcola la percentuale dallo stato del veicolo (0..1000 -> 0..100)
                const percent = Math.max(0, Math.min(100, Math.round((data.value / 1000) * 100)));
                this.vehiclePercent = percent;

                const state = this.getVehicleStateFromHealth(data.value);
                this.vehicleHealthStatus = state;

                const info = this.getVehicleStateInfo(state);
                this.vehicleHealthIcon = info.icon;
                this.vehicleHealthText = info.healthText;
                this.vehiclePenaltyText = info.penaltyText;
            }

            if (data.type === 'openUI') {
                this.playerData = data.playerData;
                this.missions = data.playerData.missions;
                this.config = data.config || {};
                this.showUI();
            } else if (data.type === 'openRouteUI') {
                this.activeMission = data.missionData;
                this.config = data.config || this.config;
                this.showRouteUI();
            } else if (data.type === 'updateRoute') {
                this.activeMission = {
                    ...this.activeMission,
                    ...data.data
                };
                if (data.data && data.data.passengerState !== undefined) {
                    this.passengerState = data.data.passengerState
                }
                // aggiorna vehiclePercent se fornito via data (alcuni messaggi includono entrambi)
                if (data.data && data.data.vehicleHealthPercent !== undefined) {
                    this.vehiclePercent = data.data.vehicleHealthPercent
                }
                this.isRouteVisible = true;
            } else if (data.type === 'hideRouteUI') {
                this.hideRouteUI();
            } else if (data.type === 'playSound') {
                this.playSound(data.fileName);
            }
        });

        document.addEventListener('keydown', (event) => {
            if (event.key === 'Escape') {
                this.hideUI();
            }
        });
    }
};

const app = Vue.createApp(BusJobApp).mount('#app');