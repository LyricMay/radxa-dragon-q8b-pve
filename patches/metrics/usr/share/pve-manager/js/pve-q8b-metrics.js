(function () {
    Ext.define('PVE.q8b.MetricsWidget', {
        extend: 'Ext.Component',
        alias: 'widget.q8bMetrics',

        initComponent: function () {
            var me = this;
            me.html = '<div class="q8b-metrics">Radxa Dragon Q8B 硬件监控: 加载中...</div>';
            me.callParent();
            me.on(
                'afterrender',
                function () {
                    // PVE.node.StatusView has a fixed height (360px); let it grow so the
                    // extra metrics row is not clipped at the bottom of the box.
                    var sv = me.up('pveNodeStatus');
                    if (sv) {
                        sv.setHeight('auto');
                        sv.updateLayout();
                    }
                    me.startPolling();
                },
                me,
            );
            me.on('destroy', me.stopPolling, me);
        },

        startPolling: function () {
            var me = this;
            me.updateMetrics();
            me.task = Ext.TaskManager.start({
                run: me.updateMetrics,
                interval: 5000,
                scope: me,
            });
        },

        stopPolling: function () {
            var me = this;
            if (me.task) {
                Ext.TaskManager.stop(me.task);
                me.task = null;
            }
        },

        updateMetrics: function () {
            var me = this;
            if (!me.rendered) {
                return;
            }
            var view = me.up('pveNodeStatus');
            var node = view && view.pveSelNode && view.pveSelNode.data && view.pveSelNode.data.node;
            if (!node) {
                return;
            }
            Proxmox.Utils.API2Request({
                url: '/nodes/' + node + '/status',
                method: 'GET',
                autoLoading: false,
                failure: function () {
                    // ignore transient errors; the next poll will retry
                },
                success: function (response) {
                    var d = response.result.data || {};
                    var q = d.q8b || {};
                    if (!q.cpu_freq_mhz && !q.gpu_freq_mhz && q.cpu_temp_c == null && q.gpu_temp_c == null) {
                        return;
                    }
                    var cpu = d.cpu != null ? (d.cpu * 100).toFixed(1) + ' %' : '-';
                    var freq =
                        q.cpu_freq_mhz != null
                            ? (q.cpu_freq_mhz / 1000).toFixed(2) +
                              ' GHz' +
                              (q.cpu_freq_max_mhz ? ' / ' + (q.cpu_freq_max_mhz / 1000).toFixed(2) + ' GHz' : '')
                            : '-';
                    var ctemp = q.cpu_temp_c != null ? q.cpu_temp_c.toFixed(1) + ' °C' : '-';
                    var gpu = q.gpu_usage != null ? q.gpu_usage.toFixed(1) + ' %' : '-';
                    var gfreq =
                        q.gpu_freq_mhz != null
                            ? q.gpu_freq_mhz + ' / ' + (q.gpu_freq_max_mhz || '?') + ' MHz'
                            : '-';
                    var gtemp = q.gpu_temp_c != null ? q.gpu_temp_c.toFixed(1) + ' °C' : '-';
                    var cell = function (label, val) {
                        return (
                            '<td style="padding:2px 12px 2px 0;color:#666;">' +
                            label +
                            '</td><td style="padding:2px 18px 2px 0;font-weight:bold;">' +
                            val +
                            '</td>'
                        );
                    };
                    var model = q.cpu_model || 'Qualcomm Snapdragon 8cx Gen 3 (SC8280XP)';
                    var clusters = q.cpu_clusters || '';
                    me.update(
                        '<div style="font-weight:bold;margin-bottom:4px;">Radxa Dragon Q8B 硬件监控</div>' +
                            '<table><tr><td style="padding:2px 12px 2px 0;color:#666;">CPU 型号</td>' +
                            '<td colspan="5" style="padding:2px 0;font-weight:bold;">' +
                            model +
                            (clusters ? ' — ' + clusters : '') +
                            '</td></tr><tr>' +
                            cell('CPU 使用率', cpu) +
                            cell('CPU 频率', freq) +
                            cell('CPU 温度', ctemp) +
                            '</tr><tr>' +
                            cell('GPU 使用率', gpu) +
                            cell('GPU 频率', gfreq) +
                            cell('GPU 温度', gtemp) +
                            '</tr></table>',
                    );
                    me.updateLayout();
                },
            });
        },
    });

    if (
        typeof PVE !== 'undefined' &&
        PVE.node &&
        PVE.node.StatusView &&
        PVE.node.StatusView.prototype &&
        Array.isArray(PVE.node.StatusView.prototype.items)
    ) {
        PVE.node.StatusView.prototype.items.push({ xtype: 'q8bMetrics', colspan: 2 });
    }
})();
