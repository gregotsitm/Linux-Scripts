require('dotenv').config();
const express = require('express');
const logger = require('./logger');
const { projectorOn, projectorOff, getProjectorStatus } = require('./projector');

const app = express();
const port = process.env.PORT || 3000;

app.use(express.json());

// Endpoint to turn on projector
app.get('/api/projector/on/:ip', async (req, res) => {
    const { ip } = req.params;
    logger.info(`API request received: Turn ON ${ip}`);

    try {
        await projectorOn(ip);
        res.json({ success: true, message: `Command ON sent successfully to ${ip}` });
    } catch (error) {
        logger.error(`API Error for ${ip}: ${error.message}`);
        res.status(500).json({
            success: false,
            error: error.message || 'Failed to turn on projector'
        });
    }
});

// Endpoint to turn off projector
app.get('/api/projector/off/:ip', async (req, res) => {
    const { ip } = req.params;
    logger.info(`API request received: Turn OFF ${ip}`);

    try {
        await projectorOff(ip);
        res.json({ success: true, message: `Command OFF sent successfully to ${ip}` });
    } catch (error) {
        logger.error(`API Error for ${ip}: ${error.message}`);
        res.status(500).json({
            success: false,
            error: error.message || 'Failed to turn off projector'
        });
    }
});

// Endpoint to get projector status
app.get('/api/projector/status/:ip', async (req, res) => {
    const { ip } = req.params;
    logger.info(`API request received: Status ${ip}`);

    try {
        const status = await getProjectorStatus(ip);
        res.json({ success: true, ip, status });
    } catch (error) {
        logger.error(`API Error for ${ip}: ${error.message}`);
        res.status(500).json({
            success: false,
            error: error.message || 'Failed to retrieve projector status'
        });
    }
});

// Start the server
app.listen(port, () => {
    logger.info(`Server listening on port ${port}`);
    logger.info(`Configured IPs from env:`);
    logger.info(`Sony: ${process.env.PROJECTOR_SONY_IP || 'Not set'}`);
    logger.info(`Epson: ${process.env.PROJECTOR_EPSON_IP || 'Not set'}`);
    logger.info(`Hitachi: ${process.env.PROJECTOR_HITACHI_IP || 'Not set'}`);
});
