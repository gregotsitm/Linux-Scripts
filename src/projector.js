const PJLink = require('pjlink');
const logger = require('./logger');

/**
 * Helper to wrap pjlink calls in a promise.
 * It will ensure disconnect is called when finished.
 */
const executeCommand = (ip, commandFn) => {
    return new Promise((resolve, reject) => {
        // Setup projector connection without password
        // Port defaults to 4352
        const projector = new PJLink(ip, 4352);

        // Add timeout setting to pjlink internal settings since default is 0 (infinite)
        // Set to 5 seconds timeout
        projector.settings.timeout = 5000;

        try {
            commandFn(projector, (err, result) => {
                // Eagerly disconnect after getting response
                projector.disconnect();

                if (err) {
                    logger.error(`Error executing command on ${ip}: ${err.message || err}`);
                    return reject(err);
                }

                resolve(result);
            });

            // To ensure safety, set a timeout to reject if pjlink hangs forever
            setTimeout(() => {
                projector.disconnect();
                reject(new Error('Command timeout after 10 seconds'));
            }, 10000);

        } catch (err) {
            // Failsafe catch if pjlink synchronous setup throws
            projector.disconnect();
            logger.error(`Unexpected exception calling projector ${ip}: ${err.message || err}`);
            reject(err);
        }
    });
};

const projectorOn = (ip) => {
    logger.info(`Sending POWER ON to ${ip}`);
    return executeCommand(ip, (projector, cb) => {
        projector.powerOn(cb);
    });
};

const projectorOff = (ip) => {
    logger.info(`Sending POWER OFF to ${ip}`);
    return executeCommand(ip, (projector, cb) => {
        projector.powerOff(cb);
    });
};

const getProjectorStatus = async (ip) => {
    logger.info(`Getting status for ${ip}`);
    try {
        const powerState = await executeCommand(ip, (projector, cb) => {
            projector.getPowerState(cb);
        });

        const errors = await executeCommand(ip, (projector, cb) => {
            projector.getErrors(cb);
        });

        const lampsResult = await executeCommand(ip, (projector, cb) => {
            projector.getLamps(cb);
        });

        // lampsResult is returned as array of arrays from the library sometimes, let's normalize
        const lamps = Array.isArray(lampsResult) ? lampsResult : [lampsResult];

        // Normalizing power state integer to a readable string based on pjlink lib definitions:
        // OFF: 0, ON: 1, COOLING_DOWN: 2, WARMING_UP: 3
        let powerStr = "UNKNOWN";
        if (powerState === 0) powerStr = "OFF";
        else if (powerState === 1) powerStr = "ON";
        else if (powerState === 2) powerStr = "COOLING_DOWN";
        else if (powerState === 3) powerStr = "WARMING_UP";

        return {
            powerState: powerStr,
            powerStateCode: powerState,
            errors: errors || null,
            lamps: lamps || []
        };
    } catch (err) {
        logger.error(`Error getting full status from ${ip}: ${err.message || err}`);
        throw err;
    }
};

module.exports = {
    projectorOn,
    projectorOff,
    getProjectorStatus
};
