import React, { useEffect } from 'react';
import { useLocation, useHistory } from 'react-router-dom';
import { translate as __ } from 'foremanReact/common/I18n';
import {
  Alert,
  Button,
  Flex,
  FlexItem,
  Stack,
  StackItem,
} from '@patternfly/react-core';

import ExecutionDisplay from './ExecutionDisplay';
import LoadingIndicator from './LoadingIndicator';
import ResultDisplay from './ResultDisplay';
import useJobPolling from './hooks/useJobPolling';
import { COMPLETED_STATUSES, ROUTES } from '../common/constants';
import { useShowMessage } from '../common/helpers';

const TaskExecution = () => {
  const location = useLocation();
  const history = useHistory();
  const showMessage = useShowMessage();

  const params = new URLSearchParams(location.search);
  const jobId = params.get('job_id');

  const {
    status: jobStatus,
    result: jobData,
    error: pollError,
    isPolling,
    submittedAt,
    completedAt,
    taskName,
    taskDescription,
    taskParameters,
    targets,
    hostGroups,
    smartProxy,
  } = useJobPolling(jobId);

  useEffect(() => {
    if (pollError) {
      showMessage(pollError);
    }
  }, [pollError, showMessage]);

  // Redirect if missing required params
  useEffect(() => {
    if (!jobId) {
      showMessage(__('Invalid task execution URL - missing job ID'));
      history.push(ROUTES.PAGES.LAUNCH_TASK);
    }
  }, [jobId, showMessage, history]);

  // Don't render if missing required params
  if (!jobId) {
    return null;
  }

  const stripAnsi = str => {
    if (!str || typeof str !== 'string') return str;
    return str.replace(
      /* eslint-disable no-control-regex */
      /[\u001b\u009b][[()#;?]*(?:[0-9]{1,4}(?:;[0-9]{0,4})*)?[0-9A-ORZcf-nqry=><]/g,
      ''
    );
  };

  const isComplete = COMPLETED_STATUSES.includes(jobStatus);
  const jobCommand = jobData?.command;
  const jobResult = jobData?.result;
  const jobLog = jobData
    ? `OpenBolt command: ${jobCommand}\n${stripAnsi(jobData.log)}`
    : '';

  const failedTargets =
    jobResult?.items
      ?.filter(item => item?.status !== 'success')
      ?.map(item => item?.target) || null;

  return (
    <Stack hasGutter>
      <StackItem>
        <Flex
          alignItems={{ default: 'alignItemsCenter' }}
          justifyContent={{ default: 'justifyContent' }}
        >
          <FlexItem>
            <Button
              variant="secondary"
              onClick={() => history.push(ROUTES.PAGES.LAUNCH_TASK)}
              className="pf-v5-u-mb-md"
            >
              {__('Run Another Task')}
            </Button>
          </FlexItem>
          <FlexItem>
            <Button
              variant="secondary"
              onClick={() =>
                history.push({
                  pathname: ROUTES.PAGES.LAUNCH_TASK,
                  state: {
                    smartProxy,
                    taskName,
                    taskParameters,
                    targets,
                    hostGroups,
                  },
                })
              }
              className="pf-v5-u-mb-md"
            >
              {__('Re-Run Task')}
            </Button>
          </FlexItem>
          {failedTargets?.length > 0 ? (
            <FlexItem>
              <Button
                variant="secondary"
                onClick={() =>
                  history.push({
                    pathname: ROUTES.PAGES.LAUNCH_TASK,
                    state: {
                      smartProxy,
                      taskName,
                      taskParameters,
                      targets: failedTargets,
                    },
                  })
                }
                className="pf-v5-u-mb-md"
              >
                {__('Re-Run failed targets')}
              </Button>
            </FlexItem>
          ) : null}
        </Flex>
      </StackItem>

      <StackItem>
        <ExecutionDisplay
          smartProxy={smartProxy}
          jobId={jobId}
          jobStatus={jobStatus}
          isPolling={isPolling}
          targets={targets}
          hostGroups={hostGroups}
          submittedAt={submittedAt}
          completedAt={completedAt}
          taskName={taskName}
          taskDescription={taskDescription}
          taskParameters={taskParameters}
        />
      </StackItem>

      {isPolling && (
        <StackItem>
          <LoadingIndicator jobStatus={jobStatus} />
        </StackItem>
      )}

      {!isPolling && jobResult && (
        <StackItem>
          <ResultDisplay jobResult={jobResult} jobLog={jobLog} />
        </StackItem>
      )}

      {!isPolling && !jobResult && isComplete && (
        <StackItem>
          <Alert variant="warning" title={__('No Results')} isInline>
            {__('No results for this task run could be retrieved.')}
          </Alert>
        </StackItem>
      )}

      {pollError && (
        <StackItem>
          <Alert variant="danger" title={__('Error')} isInline>
            {pollError}
          </Alert>
        </StackItem>
      )}
    </Stack>
  );
};

export default TaskExecution;
