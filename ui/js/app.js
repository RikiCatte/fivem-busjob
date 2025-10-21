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

                if (data.value >= 900) {
                    this.vehicleHealthStatus = 'perfect';
                    this.vehicleHealthIcon = 'img/state-perfect.png';
                    this.vehicleHealthText = 'Veicolo perfetto';
                    this.vehiclePenaltyText = '';
                } else if (data.value >= 750) {
                    this.vehicleHealthStatus = 'good';
                    this.vehicleHealthIcon = 'img/state-good.png';
                    this.vehicleHealthText = 'Veicolo buono';
                    this.vehiclePenaltyText = '-10% guadagno';
                } else if (data.value >= 500) {
                    this.vehicleHealthStatus = 'fair';
                    this.vehicleHealthIcon = 'img/state-fair.png';
                    this.vehicleHealthText = 'Veicolo danneggiato';
                    this.vehiclePenaltyText = '-20% guadagno';
                } else if (data.value >= 200) {
                    this.vehicleHealthStatus = 'poor';
                    this.vehicleHealthIcon = 'img/state-poor.png';
                    this.vehicleHealthText = 'Veicolo molto danneggiato';
                    this.vehiclePenaltyText = '-50% guadagno';
                } else {
                    this.vehicleHealthStatus = 'fail';
                    this.vehicleHealthIcon = 'img/state-fail.png';
                    this.vehicleHealthText = 'Veicolo distrutto';
                    this.vehiclePenaltyText = 'Missione fallita';
                }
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
                this.isRouteVisible = true;
            } else if (data.type === 'hideRouteUI') {
                this.hideRouteUI();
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